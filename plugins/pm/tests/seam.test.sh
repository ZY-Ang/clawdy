#!/bin/sh
# Structural checks that binaries reach the backend only through the provider functions.
#
# sh plugins/pm/tests/seam.test.sh

set -u
HERE=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
BIN=$HERE/../bin
LIB=$HERE/../lib
fails=0 ran=0
ok()  { ran=$((ran+1)); printf 'ok   %s\n' "$1"; }
bad() { ran=$((ran+1)); fails=$((fails+1)); printf 'FAIL %s\n' "$1"; [ -n "${2:-}" ] && printf '       %s\n' "$2"
        return 0; }

# Comment lines may mention gh.
for f in "$BIN"/*; do
  b=$(basename "$f")
  hits=$(grep -n "^[^#]*\bgh " "$f" 2>/dev/null | grep -v "provider_" || true)
  if [ -z "$hits" ]; then ok "$b goes through the provider"
  else bad "$b calls gh directly" "$hits"; fi
done

for f in "$BIN"/*; do
  b=$(basename "$f")
  # interview-window is local only and needs no provider.
  case "$b" in interview-window) continue ;; esac
  if grep -q 'provider_[a-z]' "$f" 2>/dev/null; then
    if grep -q 'pm_load_provider' "$f"; then ok "$b loads a provider through the loader"
    else bad "$b calls provider_* without loading one" ""; fi
  fi
  if grep -q 'provider-github\.sh\|provider-[a-z]*\.sh' "$f" 2>/dev/null; then
    bad "$b hardcodes a provider file instead of using PM_PROVIDER" \
        "$(grep -n 'provider-[a-z]*\.sh' "$f" | head -1)"
  fi
done

# The agent mark must have one definition.
n=$(grep -l "AGENT_MARK\|MARK='" "$BIN"/* "$LIB"/* 2>/dev/null | wc -l | tr -d ' ')
lit=$(grep -c "MARK='🤖'" "$LIB/agent-prefix.sh" 2>/dev/null || echo 0)
[ "$lit" -eq 1 ] && ok "the agent mark is defined once, in agent-prefix.sh" \
  || bad "mark defined once" "found $lit literals in the lib"
others=$(grep -ln "MARK='🤖'" "$BIN"/* 2>/dev/null || true)
[ -z "$others" ] && ok "and no binary carries its own copy" \
  || bad "a binary redefines the mark" "$others"

miss=0
for fn in provider_name provider_pr_ref_mark provider_available \
          provider_issues provider_issue \
          provider_comment provider_label provider_create_issue \
          provider_close_issue provider_issue_labels provider_needs_human \
          provider_ensure_label provider_link provider_unlink \
          provider_issue_id provider_blocked_by provider_open_draft_pr \
          provider_find_pr provider_pr_activity provider_supports_deps ; do
  for p in provider-github.sh provider-gitea.sh; do
    grep -q "^$fn()" "$LIB/$p" || { miss=1; bad "$fn is named in the contract but not implemented in $p"; }
  done
done
[ "$miss" -eq 0 ] && ok "every function the contract names is implemented"



TMPL=${TMPDIR:-/tmp}/seam-provider.$$
mkdir -p "$TMPL"
trap 'rm -rf "$TMPL"' EXIT INT TERM
cat > "$TMPL/provider-fake.sh" <<'EOF'
provider_name() { printf 'fake'; }
provider_available() { return 0; }
EOF
cat > "$TMPL/load-provider.sh" < "$LIB/load-provider.sh"

loadp() { ( PM_LIB="$TMPL" PM_PROVIDER="$1" sh -c '. "$PM_LIB/load-provider.sh"
            pm_load_provider || exit $?
            provider_name' ) 2>&1; }
loadrc() { ( PM_LIB="$TMPL" PM_PROVIDER="$1" sh -c '. "$PM_LIB/load-provider.sh"
             pm_load_provider' >/dev/null 2>&1 ); echo $?; }

[ "$(loadp fake)" = "fake" ] && ok "PM_PROVIDER selects a different provider" \
  || bad "selects a provider" "$(loadp fake)"

[ "$(loadrc nope)" -eq 2 ] && ok "an unknown provider exits 2" || bad "unknown provider -> 2"
case "$(loadp nope)" in *"no provider 'nope'"*) ok "and names what it looked for" ;;
  *) bad "names the missing file" "$(loadp nope)" ;; esac
case "$(loadp nope)" in *"available:"*fake*) ok "and lists what it did find" ;;
  *) bad "lists available" "$(loadp nope)" ;; esac

# A provider missing the contract must fail at load, not later.
: > "$TMPL/provider-empty.sh"
[ "$(loadrc empty)" -eq 2 ] && ok "a provider missing the contract exits 2, not later" \
  || bad "empty provider -> 2"
case "$(loadp empty)" in *PROVIDERS.md*) ok "and points at the contract" ;;
  *) bad "points at PROVIDERS.md" "$(loadp empty)" ;; esac

# A provider name must not reach outside the lib directory.
[ "$(loadrc ../../etc/passwd)" -eq 2 ] && ok "a name with a path in it is refused" \
  || bad "path traversal refused"


. "$LIB/provider-github.sh"
tri() { provider_is_triaged "$1"; echo $?; }

[ "$(provider_pr_ref_mark)" = "#" ] && ok "github references a PR with #" || bad "github mark"
( . "$LIB/provider-gitlab.sh"; [ "$(provider_pr_ref_mark)" = "!" ] ) \
  && ok "gitlab references an MR with !" || bad "gitlab mark"
( . "$LIB/provider-gitea.sh"; [ "$(provider_pr_ref_mark)" = "#" ] ) \
  && ok "gitea references a PR with #: one number space, like github" || bad "gitea mark"

[ "$(tri '{"labels":[{"name":"priority-low"},{"name":"urgency-low"},{"name":"size-s"}]}')" -eq 0 ] \
  && ok "all three axes present -> triaged" || bad "triaged -> 0"
[ "$(tri '{"labels":[{"name":"priority-low"}]}')" -eq 1 ] \
  && ok "one axis missing -> not triaged" || bad "partial -> 1"
[ "$(tri '{"labels":[]}')" -eq 1 ] && ok "no axes at all -> not triaged" || bad "none -> 1"
# is_triaged must accept string labels too.
[ "$(tri '{"labels":["priority-low","urgency-low","size-s"]}')" -eq 0 ] \
  && ok "string labels -> triaged, same as objects" || bad "string labels -> 0"
[ "$(tri '{"labels":["priority-low"]}')" -eq 1 ] \
  && ok "string labels, one axis missing -> not triaged" || bad "partial strings -> 1"
[ "$(tri 'not json')" -eq 2 ] && ok "unusable input -> cannot tell, never triaged" || bad "bad input -> 2"

# A caller that gets 2 must say so rather than rank silently.
cat > "$TMPL/i.json" <<'EOF'
[{"number":1,"title":"chosen","state":"OPEN","labels":[{"name":"priority-high"},{"name":"urgency-low"},{"name":"size-s"}],
  "createdAt":"2026-08-19T00:00:00Z","comments":[],"blockedBy":[]},
 {"number":2,"title":"nobody chose","state":"OPEN","labels":[],
  "createdAt":"2026-08-19T00:00:00Z","comments":[],"blockedBy":[]}]
EOF
why=$(BACKLOG_ISSUES_JSON="$TMPL/i.json" BACKLOG_NOW=1787184000 sh "$HERE/../bin/backlog-queue" --why 2>&1)
case "$why" in *"UNTRIAGED: priority"*) ok "an unranked row says its priority was not supplied" ;;
  *) bad "reports defaulted provenance" "$why" ;; esac
case "$why" in *"not a decision"*) ok "and says the priority shown is a default, not a ranking" ;;
  *) bad "says the priority is a default" "$why" ;; esac
n=$(printf '%s\n' "$why" | grep -c 'UNTRIAGED:')
[ "$n" -eq 1 ] && ok "and the row someone did rank carries no such note" \
  || bad "provenance note is not selective" "got $n notes"

for m in "$HERE"/../../*/.claude-plugin/plugin.json; do
  [ -f "$m" ] || continue
  v=$(sed -n 's/.*"version"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' "$m" | head -1)
  n=$(sed -n 's/.*"name"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' "$m" | head -1)
  case "$v" in
    0.*) ok "$n is pre-1.0 ($v)" ;;
    *)   bad "$n claims $v -- nothing here is stable yet" ;;
  esac
done

# gh sends label objects and glab sends strings, and .name on a string is a jq error.
# Require positive output, since an empty one passes any "no error" check.
LBLTMP=${TMPDIR:-/tmp}/seam-labels.$$
mklbl() { printf '[{"number":1,"title":"needle-title","state":"OPEN","labels":%s,"createdAt":"2026-08-20T00:00:00Z","updatedAt":"2026-08-20T00:00:00Z","comments":[],"blockedBy":[]}]\n' "$1" > "$LBLTMP"; }
lblrun() { BACKLOG_ISSUES_JSON="$LBLTMP" BACKLOG_NOW=1787184000 sh "$BIN/$1" 2>&1; }

for shape in '["task","priority-high","size-s","urgency-low"]' '[{"name":"task"},{"name":"priority-high"},{"name":"size-s"},{"name":"urgency-low"}]'; do
  case "$shape" in '["task"'*) kind=string ;; *) kind=object ;; esac
  mklbl "$shape"
  for b in backlog-queue backlog-cluster backlog-triage; do
    out=$(lblrun "$b"); rc=$?
    # cluster and triage print no title, so require a sane exit and some output.
    if [ "$rc" -le 1 ] && [ -n "$out" ]
    then ok "$b reads $kind labels"
    else bad "$b reads $kind labels" "exit $rc: $(printf '%s' "$out" | head -2)"; fi
  done
done

# claim and release read a single issue, which the loop above misses.
ONETMP=${TMPDIR:-/tmp}/seam-one.$$
for shape in '["task","claimed"]' '[{"name":"task"},{"name":"claimed"}]'; do
  case "$shape" in '["task"'*) kind=string ;; *) kind=object ;; esac
  printf '{"number":1,"title":"needle-title","state":"OPEN","labels":%s,"createdAt":"2026-08-20T00:00:00Z","updatedAt":"2026-08-20T00:00:00Z","comments":[],"blockedBy":[]}\n' "$shape" > "$ONETMP"
  # release has no --dry-run, so drive it with --reason.
  out=$(BACKLOG_ISSUE_JSON="$ONETMP" BACKLOG_NOW=1787184000 sh "$BIN/backlog-claim" 1 --dry-run 2>&1)
  case "$out" in
    *"Cannot index string"*|*"unknown option"*) bad "backlog-claim reads $kind labels" "$out" ;;
    *) ok "backlog-claim reads $kind labels" ;;
  esac
  out=$(BACKLOG_ISSUE_JSON="$ONETMP" BACKLOG_NOW=1787184000 sh "$BIN/backlog-release" 1 --reason "seam test" 2>&1)
  case "$out" in
    *"Cannot index string"*|*"unknown option"*) bad "backlog-release reads $kind labels" "$out" ;;
    *) ok "backlog-release reads $kind labels" ;;
  esac
done
# Malformed labels must degrade to "no labels" instead of aborting.
for shape in '[null]' '[123]' '[{"id":7}]' '[["nested"]]' '{"nodes":[{"name":"task"}]}'; do
  mklbl "$shape"
  for b in backlog-queue backlog-cluster backlog-triage; do
    out=$(lblrun "$b"); rc=$?
    if [ "$rc" -le 1 ] && [ -n "$out" ]
    then ok "$b degrades on $shape"
    else bad "$b degrades on $shape" "exit $rc: $(printf '%s' "$out" | head -1)"; fi
  done
done
rm -f "$LBLTMP" "$ONETMP" 2>/dev/null

# jq's fromdateiso8601 rejects fractional seconds, which GitLab sends.
# A failed parse falls back to now without an error, so compare the answers.
AGETMP=${TMPDIR:-/tmp}/seam-age.$$
agefirst() {
  printf '[{"number":1,"title":"aged-low","state":"OPEN","labels":["task","priority-low","size-s","urgency-low"],"createdAt":"%s","updatedAt":"%s","comments":[],"blockedBy":[]},{"number":2,"title":"fresh-med","state":"OPEN","labels":["task","priority-med","size-s","urgency-low"],"createdAt":"2026-08-19T00:00:00Z","updatedAt":"2026-08-19T00:00:00Z","comments":[],"blockedBy":[]}]\n' "$1" "$1" > "$AGETMP"
  BACKLOG_ISSUES_JSON="$AGETMP" BACKLOG_NOW=1787184000 ESCALATE_DAYS=30 sh "$BIN/backlog-queue" 2>&1 | head -1
}
stalefirst() {
  printf '[{"number":1,"title":"aged-claim","state":"OPEN","labels":["task","claimed"],"createdAt":"%s","updatedAt":"%s","comments":[],"blockedBy":[]}]\n' "$1" "$1" > "$AGETMP"
  BACKLOG_ISSUES_JSON="$AGETMP" BACKLOG_NOW=1787184000 STALE_HOURS=24 sh "$BIN/backlog-triage" 2>&1
}

zq=$(agefirst "2020-01-01T00:00:00Z")
nowq=$(agefirst "2026-08-19T00:00:00Z")
case "$zq" in *aged-low*) ok "an old Z stamp escalates above a fresher higher priority" ;;
  *) bad "Z ageing" "$zq" ;; esac
case "$nowq" in *fresh-med*) ok "and a fresh one does not" ;; *) bad "fresh control" "$nowq" ;; esac

# Every stamp form must date the same as plain Z.
for stamp in "2020-01-01T00:00:00.895Z" "2020-01-01T00:00:00+00:00" "2020-01-01T00:00:00.895+00:00"; do
  got=$(agefirst "$stamp")
  if [ "$got" = "$zq" ] && [ "$got" != "$nowq" ]
  then ok "backlog-queue dates $stamp as it dates Z"
  else bad "backlog-queue dates $stamp as it dates Z" "got=[$got] z=[$zq] now=[$nowq]"; fi

  got=$(stalefirst "$stamp")
  case "$got" in
    *"stale claims"*) ok "backlog-triage dates $stamp as it dates Z" ;;
    *) bad "backlog-triage dates $stamp as it dates Z" "an aged claim was not reported stale" ;;
  esac
done
case "$(stalefirst "2020-01-01T00:00:00Z")" in
  *"stale claims"*) ok "the triage Z control reports stale" ;;
  *) bad "triage Z control" "$(stalefirst "2020-01-01T00:00:00Z")" ;;
esac
case "$(stalefirst "2026-08-19T23:00:00Z")" in
  *"stale claims"*) bad "a fresh claim is not stale" ;;
  *) ok "and a fresh claim is not reported stale" ;;
esac

# An unparseable stamp means unknown age, not epoch 0.
for stamp in "2020-01-01T00:00:00+05:30" "not-a-date" ""; do
  got=$(agefirst "$stamp")
  if [ "$got" = "$nowq" ]
  then ok "backlog-queue treats an unparsed stamp as now, not epoch 0 [$stamp]"
  else bad "backlog-queue unparsed-stamp direction [$stamp]" "got=[$got] wanted=[$nowq]"; fi
  case "$(stalefirst "$stamp")" in
    *"stale claims"*) bad "backlog-triage unparsed-stamp direction [$stamp]" "reported stale" ;;
    *) ok "backlog-triage treats an unparsed stamp as now [$stamp]" ;;
  esac
done
rm -f "$AGETMP" 2>/dev/null

# A scan that cannot run must say so.
JQSHIM=${TMPDIR:-/tmp}/seam-jqshim.$$
mkdir -p "$JQSHIM"
REALJQ=$(command -v jq)
printf '#!/bin/sh\ncase "$*" in *"--arg check"*) echo "jq: forced failure" >&2; exit 5 ;; esac\nexec %s "$@"\n' "$REALJQ" > "$JQSHIM/jq"
chmod +x "$JQSHIM/jq"
printf '[{"number":1,"title":"t","state":"OPEN","labels":["task","claimed"],"createdAt":"2026-08-20T00:00:00Z","updatedAt":"2026-08-20T00:00:00Z","comments":[],"blockedBy":[]}]\n' > "$JQSHIM/i.json"
out=$(PATH="$JQSHIM:$PATH" BACKLOG_ISSUES_JSON="$JQSHIM/i.json" BACKLOG_NOW=1787184000 sh "$BIN/backlog-triage" 2>&1); rc=$?
[ "$rc" -eq 2 ] && ok "a failing scan exits 2, not jq's own code" || bad "scan failure exit" "got $rc"
case "$out" in
  *"could not scan the issue list"*) ok "and names the failure instead of dying silently" ;;
  *) bad "scan failure diagnostic" "out=[$out]" ;;
esac
rm -rf "$JQSHIM" 2>/dev/null

# PM_REPO sets the destination repo, and --repo overrides it.
REPOTMP=${TMPDIR:-/tmp}/seam-repo.$$
mkdir -p "$REPOTMP/bin"
. "$HERE/lib/gh-free.sh"
REPOPATH=$(gh_free_path "$REPOTMP/nogh")
printf '#!/bin/sh\nprintf "%%s\\n" "$*" >> "%s/args"\ncase "$1" in label) exit 0 ;; esac\necho "https://github.com/o/r/issues/42"\n' "$REPOTMP" > "$REPOTMP/bin/gh"
chmod +x "$REPOTMP/bin/gh"
rargs() { rm -f "$REPOTMP/args"; ( PATH="$REPOTMP/bin:$REPOPATH"; export PATH; "$@" >/dev/null 2>&1 ); cat "$REPOTMP/args" 2>/dev/null; }

out=$(rargs env PM_REPO=owner/configured CLAUDE_QUESTIONS_NO_PERSIST=1 sh "$BIN/file-issue" task "t" --priority low --urgency low --size s)
case "$out" in *"--repo owner/configured"*) ok "PM_REPO reaches the backend" ;;
  *) bad "PM_REPO reaches the backend" "argv: $(printf '%s' "$out" | head -1)" ;; esac

out=$(rargs env PM_REPO=owner/configured CLAUDE_QUESTIONS_NO_PERSIST=1 sh "$BIN/file-issue" task "t" --priority low --urgency low --size s --repo owner/explicit)
case "$out" in *"--repo owner/explicit"*) ok "--repo overrides PM_REPO" ;;
  *) bad "--repo overrides PM_REPO" "argv: $(printf '%s' "$out" | head -1)" ;; esac

out=$(rargs env CLAUDE_QUESTIONS_NO_PERSIST=1 sh "$BIN/file-issue" task "t" --priority low --urgency low --size s)
case "$out" in *--repo*) bad "no PM_REPO means no --repo" "argv: $(printf '%s' "$out" | head -1)" ;;
  *) ok "with neither set, the cwd fallback is untouched" ;; esac

out=$(rargs env PM_REPO=owner/configured CLAUDE_QUESTIONS_NO_PERSIST=1 sh "$BIN/ask-async" "q" --blocked-on access --context c --assume a)
case "$out" in *"--repo owner/configured"*) ok "ask-async honours PM_REPO" ;;
  *) bad "ask-async honours PM_REPO" "argv: $(printf '%s' "$out" | head -1)" ;; esac

for b in backlog-queue check-replies backlog-triage; do
  case "$(grep -c 'REPO=${PM_REPO:-}' "$BIN/$b")" in
    0) bad "$b reads PM_REPO" "still initialises REPO empty" ;;
    *) ok "$b reads PM_REPO" ;;
  esac
done
rm -rf "$REPOTMP" 2>/dev/null

# --repo must reach every provider function.
PRTMP=${TMPDIR:-/tmp}/seam-prov.$$
mkdir -p "$PRTMP/bin"
PRPATH=$(gh_free_path "$PRTMP/nogh")
cat > "$PRTMP/bin/gh" <<GHFAKE
#!/bin/sh
printf '%s\n' "\$*" >> "$PRTMP/args"
case "\$1" in
  repo)  echo '{"nameWithOwner":"ambient/from-cwd"}'; echo "ambient/from-cwd" ;;
  issue) echo '[]' ;;
  api)   echo '[]' ;;
  *)     echo '[]' ;;
esac
GHFAKE
chmod +x "$PRTMP/bin/gh"
prov() { rm -f "$PRTMP/args"; ( PATH="$PRTMP/bin:$PRPATH"; export PATH
        . "$LIB/provider-github.sh"; "$@" >/dev/null 2>&1 ); cat "$PRTMP/args" 2>/dev/null; }

# A probe sent to another repo silently drops blockedBy.
out=$(prov provider_issues owner/target)
probe=$(printf '%s' "$out" | grep 'blockedBy' | head -1)
case "$probe" in
  *"--repo owner/target"*) ok "the deps probe asks about the repo being listed" ;;
  *) bad "probe carries the repo" "probe argv: ${probe:-<none>}" ;;
esac

for fn in provider_issue_id provider_blocked_by; do
  out=$(prov "$fn" 5 owner/target)
  case "$out" in
    *"repo view"*) bad "$fn does not fall back to cwd" "it ran: gh repo view" ;;
    *"owner/target"*) ok "$fn uses the repo it was given" ;;
    *) bad "$fn uses the repo it was given" "argv: $(printf '%s' "$out" | head -1)" ;;
  esac
done
out=$(prov provider_link 5 999 owner/target)
case "$out" in
  *"repo view"*) bad "provider_link does not fall back to cwd" "it ran: gh repo view" ;;
  *"owner/target"*) ok "provider_link uses the repo it was given" ;;
  *) bad "provider_link uses the repo it was given" "argv: $(printf '%s' "$out" | head -1)" ;;
esac
out=$(prov provider_unlink 5 999 owner/target)
case "$out" in
  *"repo view"*) bad "provider_unlink does not fall back to cwd" "it ran: gh repo view" ;;
  *"owner/target"*) ok "provider_unlink uses the repo it was given" ;;
  *) bad "provider_unlink uses the repo it was given" "argv: $(printf '%s' "$out" | head -1)" ;;
esac

out=$(prov provider_issue_id 5)
case "$out" in *"repo view"*) ok "with no repo, cwd inference is unchanged" ;;
  *) bad "no-repo fallback" "argv: $(printf '%s' "$out" | head -1)" ;; esac

for f in provider-github.sh provider-gitlab.sh provider-gitea.sh; do
  if grep -qE '^provider_supports_deps\(\)' "$LIB/$f"; then
    if grep -A4 '^provider_supports_deps()' "$LIB/$f" | grep -q '\${1'; then
      ok "$f: supports_deps accepts a repo"
    else bad "$f: supports_deps accepts a repo" "takes no argument"; fi
  fi
done
case "$(grep 'provider_supports_deps' "$LIB/PROVIDERS.md" | head -1)" in
  *'<repo>'*) ok "the contract documents the argument" ;;
  *) bad "contract documents supports_deps <repo>" "$(grep 'provider_supports_deps' "$LIB/PROVIDERS.md" | head -1)" ;;
esac
rm -rf "$PRTMP" 2>/dev/null

# An apostrophe inside a single-quoted jq program breaks the script, and only sh -n catches it.
for f in "$BIN"/*; do
  [ -f "$f" ] || continue
  if sh -n "$f" 2>/dev/null; then ok "$(basename "$f") parses as sh"
  else bad "$(basename "$f") parses as sh" "$(sh -n "$f" 2>&1 | head -1)"; fi
done
for f in "$HERE"/../lib/*.sh; do
  [ -f "$f" ] || continue
  if sh -n "$f" 2>/dev/null; then ok "$(basename "$f") parses as sh"
  else bad "$(basename "$f") parses as sh" "$(sh -n "$f" 2>&1 | head -1)"; fi
done

# A PR, no PR and could not ask must stay distinct.
ACTMP=${TMPDIR:-/tmp}/seam-act.$$
mkdir -p "$ACTMP/bin"
cat > "$ACTMP/bin/gh" <<GHFAKE
#!/bin/sh
printf '%s\n' "\$*" >> "$ACTMP/args"
[ "\${FAKE_GH_FAIL:-0}" = 1 ] && { echo "gh: HTTP 502" >&2; exit 1; }
cat "\${FAKE_GH_PRS:-/dev/null}"
GHFAKE
chmod +x "$ACTMP/bin/gh"
# A new farm, since the earlier one is already deleted.
ACPATH=$(gh_free_path "$ACTMP/nogh")
act() { ( PATH="$ACTMP/bin:$ACPATH"; export PATH; . "$LIB/provider-github.sh"; "$@" ); }
printf '[{"isDraft":true,"updatedAt":"2026-08-19T23:00:00Z"}]' > "$ACTMP/draft.json"
printf '[]' > "$ACTMP/none.json"

out=$(FAKE_GH_PRS="$ACTMP/draft.json" act provider_pr_activity feat/x owner/target)
[ "$out" = "$(printf 'true\t2026-08-19T23:00:00Z')" ] && ok "github pr-activity prints draft and updatedAt" \
  || bad "github pr-activity" "[$out]"
rm -f "$ACTMP/args"
FAKE_GH_PRS="$ACTMP/none.json" act provider_pr_activity feat/x owner/target >/dev/null
case "$(cat "$ACTMP/args")" in *"--head feat/x"*"--repo owner/target"*) ok "and asks about that branch in that repo" ;;
  *) bad "branch and repo carried" "$(cat "$ACTMP/args")" ;; esac
out=$(FAKE_GH_PRS="$ACTMP/none.json" act provider_pr_activity feat/x owner/target); r=$?
[ "$r" -eq 0 ] && [ -z "$out" ] && ok "no PR on the branch is empty output and success" || bad "no PR" "rc=$r [$out]"
FAKE_GH_FAIL=1 act provider_pr_activity feat/x owner/target >/dev/null 2>&1; r=$?
[ "$r" -ne 0 ] && ok "a failing gh is not 'no PR' -- the status is gh's, not jq's" || bad "gh failure masked" "rc=$r"

printf '[{"number":7}]' > "$ACTMP/one.json"
out=$(FAKE_GH_PRS="$ACTMP/one.json" act provider_find_pr feat/x owner/target)
[ "$out" = 7 ] && ok "github find-pr returns the PR number" || bad "find-pr number" "[$out]"
out=$(FAKE_GH_PRS="$ACTMP/none.json" act provider_find_pr feat/x owner/target); r=$?
[ "$r" -eq 0 ] && [ -z "$out" ] && ok "find-pr with no PR is empty output and success" || bad "find-pr no PR" "rc=$r [$out]"
FAKE_GH_FAIL=1 act provider_find_pr feat/x owner/target >/dev/null 2>&1; r=$?
[ "$r" -ne 0 ] && ok "a failing gh is not 'no PR' for find-pr either" || bad "find-pr masks gh failure" "rc=$r"
rm -rf "$ACTMP"

echo "---"
if [ "$fails" -eq 0 ]; then echo "$ran passed"; else echo "$fails of $ran failed"; fi
exit $([ "$fails" -eq 0 ] && echo 0 || echo 1)
