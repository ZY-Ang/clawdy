#!/bin/sh
# The claim protocol of backlog-claim and backlog-release, with a fake gh and a real git remote.
#
# sh plugins/pm/tests/claim.test.sh

set -u
HERE=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
BIN=$HERE/../bin
TMP=${TMPDIR:-/tmp}/claim-test.$$
mkdir -p "$TMP/bin"
trap 'rm -rf "$TMP"' EXIT INT TERM

command -v jq  >/dev/null 2>&1 || { echo "claim.test: jq required" >&2; exit 1; }
command -v git >/dev/null 2>&1 || { echo "claim.test: git required" >&2; exit 1; }
# gh is faked, so hide any real one from PATH.
. "$HERE/lib/gh-free.sh"
PATH=$(gh_free_path "$TMP/nogh"); export PATH

fails=0 ran=0
ok()  { ran=$((ran+1)); printf 'ok   %s\n' "$1"; }
bad() { ran=$((ran+1)); fails=$((fails+1)); printf 'FAIL %s\n' "$1"; [ -n "${2:-}" ] && printf '       %s\n' "$2"
        return 0; }

CALLS=$TMP/gh-calls
cat > "$TMP/bin/gh" <<'EOF'
#!/bin/sh
printf '%s\n' "$*" >> "$GH_CALLS"
case "$1 $2" in
  "pr list")   [ "${GH_PR_LIST_FAIL:-0}" = 1 ] && { echo "gh: HTTP 502" >&2; exit 1; }
               [ "${GH_PR_EXISTS:-0}" = 1 ] && echo '[{"number":7}]' || echo '[]' ;;
  "pr create") cat > "$GH_CALLS.body"
               [ "${GH_PR_CREATE_FAIL:-0}" = 1 ] && { echo "gh: head branch not found" >&2; exit 1; }
               echo "https://github.com/o/n/pull/9" ;;
  "issue view") cat "$GH_ISSUE" ;;
  *) : ;;
esac
exit "${GH_RC:-0}"
EOF
chmod +x "$TMP/bin/gh"
export GH_CALLS=$CALLS

mkrepo() {
  rm -rf "$TMP/up" "$TMP/wt"; : > "$CALLS"
  git init -q --bare "$TMP/up"
  git init -q "$TMP/wt"
  ( cd "$TMP/wt"
    git config user.email t@t; git config user.name t
    git commit -q --allow-empty -m base
    git branch -M main
    git remote add origin "$TMP/up"
    git push -q -u origin main ) 2>/dev/null
}

issue() { printf '%s' "$1" > "$TMP/issue.json"; export GH_ISSUE=$TMP/issue.json; }
OPEN='{"number":42,"title":"Fix the parser, twice","state":"OPEN","labels":[]}'

claim()   { ( cd "$TMP/wt" && PATH="$TMP/bin:$PATH" BACKLOG_NOW=1787184000 \
            BACKLOG_ISSUE_JSON=$TMP/issue.json sh "$BIN/backlog-claim" "$@" 2>&1 ); }
release() { ( cd "$TMP/wt" && PATH="$TMP/bin:$PATH" \
            BACKLOG_ISSUE_JSON=$TMP/issue.json sh "$BIN/backlog-release" "$@" 2>&1 ); }
# Drop the binary name so it is not passed to the script as the issue number.
rc_of()   { _b=$1; shift
            ( cd "$TMP/wt" && PATH="$TMP/bin:$PATH" BACKLOG_NOW=1787184000 \
              BACKLOG_ISSUE_JSON=$TMP/issue.json sh "$BIN/$_b" "$@" >/dev/null 2>&1 ); echo $?; }

mkrepo; issue "$OPEN"
out=$(claim 42)
case "$out" in *"claimed #42"*) ok "claims an open issue" ;; *) bad "claims an open issue" "$out" ;; esac
case "$out" in *"claude/fix-the-parser-twice"*) ok "branch name comes from the title" ;; *) bad "branch name from title" "$out" ;; esac

if grep -q 'pr create .*--draft' "$CALLS"; then ok "opens the pull request as a DRAFT"
else bad "opens a draft PR" "$(cat "$CALLS")"; fi
if grep -q 'pr create' "$CALLS" && grep -q 'issue edit .*--add-label claimed' "$CALLS"; then
  ok "and labels the issue claimed"
else bad "labels claimed" "$(cat "$CALLS")"; fi

# The PR must exist before the label, or the queue hides an issue with no work on it.
pr_line=$(grep -n 'pr create' "$CALLS" | head -1 | cut -d: -f1)
lbl_line=$(grep -n 'add-label claimed' "$CALLS" | head -1 | cut -d: -f1)
if [ -n "$pr_line" ] && [ -n "$lbl_line" ] && [ "$pr_line" -lt "$lbl_line" ]; then
  ok "PR is created before the label, not after"
else bad "PR before label" "pr=$pr_line label=$lbl_line"; fi

# Adding a label the repo does not have fails.
if grep -q 'label create claimed' "$CALLS"; then
  ok "ensures the claimed label exists"
else bad "ensures the claimed label" "$(cat "$CALLS")"; fi
lc_line=$(grep -n 'label create claimed' "$CALLS" | head -1 | cut -d: -f1)
if [ -n "$lc_line" ] && [ "$lc_line" -lt "$lbl_line" ]; then
  ok "and creates it before adding it"
else bad "creates the label before the add" "create=$lc_line add=$lbl_line"; fi

if ( cd "$TMP/wt" && git rev-parse --verify --quiet refs/remotes/origin/claude/fix-the-parser-twice >/dev/null ); then
  ok "the checkout can see the branch as origin/<branch>"
else bad "the checkout can see the branch as origin/<branch>"; fi
if ( cd "$TMP/up" && git rev-parse --verify --quiet claude/fix-the-parser-twice >/dev/null ); then
  ok "and was pushed to the remote"
else bad "branch pushed"; fi
if ( cd "$TMP/up" && git log -1 --format=%s claude/fix-the-parser-twice | grep -q 'claim #42' ); then
  ok "the claim is recorded in git history too"
else bad "claim commit"; fi
if grep -q 'issue comment 42' "$CALLS"; then ok "and commented on the issue"
else bad "comment posted" "$(cat "$CALLS")"; fi

# The closing keyword belongs in the editable PR body, since an issue can span several PRs.
msg=$( cd "$TMP/up" && git log -1 --format=%B claude/fix-the-parser-twice )
if printf '%s' "$msg" | grep -Eiq '(close|fix|resolve)[sd]? #42'; then
  bad "the claim commit carries no closing keyword" "$msg"
else ok "the claim commit carries no closing keyword"; fi
if grep -q 'Closes #42' "$CALLS.body" 2>/dev/null; then ok "the draft PR body closes the issue"
else bad "the draft PR body closes the issue" "$(cat "$CALLS.body" 2>/dev/null)"; fi

# Branching from HEAD would stack claims on each other.
mkrepo; issue "$OPEN"
( cd "$TMP/wt" && git checkout -q -b other && git commit -q --allow-empty -m "other work"
  echo dirty > notes.txt ) 2>/dev/null
rm -rf "$TMP/elsewhere"; git clone -q -b main "$TMP/up" "$TMP/elsewhere" 2>/dev/null
( cd "$TMP/elsewhere" && git config user.email t@t && git config user.name t \
  && git commit -q --allow-empty -m "base moved" && git push -q origin main ) 2>/dev/null
here() { ( cd "$TMP/wt" && git symbolic-ref HEAD && git rev-parse HEAD && git status --porcelain ) 2>&1; }
before=$(here)
out=$(claim 42 --base main)
parent=$( cd "$TMP/up" && git rev-parse claude/fix-the-parser-twice^ 2>&1 )
base=$( cd "$TMP/up" && git rev-parse main )
[ "$parent" = "$base" ] && ok "claimed from another branch, the claim's parent is the remote base" \
  || bad "claimed from another branch, the claim's parent is the remote base" "parent=$parent base=$base $out"
after=$(here)
[ "$before" = "$after" ] && ok "and the caller's branch, HEAD and working tree are unchanged" \
  || bad "and the caller's branch, HEAD and working tree are unchanged" "before=[$before] after=[$after]"

mkrepo; issue "$OPEN"
export GH_PR_CREATE_FAIL=1; claim 42 >/dev/null; unset GH_PR_CREATE_FAIL
( cd "$TMP/wt" && git checkout -q --detach origin/claude/fix-the-parser-twice \
  && git commit -q --allow-empty -m "pushed work" \
  && git push -q origin HEAD:refs/heads/claude/fix-the-parser-twice && git checkout -q main ) 2>/dev/null
tip=$( cd "$TMP/up" && git rev-parse claude/fix-the-parser-twice )
out=$(claim 42); r=$?
case "$r $out" in "0 "*"claimed #42"*) ok "a re-run after a failed PR create completes the claim" ;;
  *) bad "a re-run after a failed PR create completes the claim" "rc=$r $out" ;; esac
parent=$( cd "$TMP/up" && git rev-parse claude/fix-the-parser-twice^ 2>&1 )
[ "$parent" = "$tip" ] && ok "and builds on the branch already on the remote" \
  || bad "and builds on the branch already on the remote" "parent=$parent tip=$tip"

mkrepo; issue "$OPEN"
( cd "$TMP/wt" && git checkout -q -b claude/fix-the-parser-twice && git commit -q --allow-empty -m "early work" \
  && git checkout -q main ) 2>/dev/null
work=$( cd "$TMP/wt" && git rev-parse claude/fix-the-parser-twice )
claim 42 >/dev/null
parent=$( cd "$TMP/up" && git rev-parse claude/fix-the-parser-twice^ 2>&1 )
[ "$parent" = "$work" ] && ok "an existing local branch is the claim's parent" \
  || bad "an existing local branch is the claim's parent" "parent=$parent work=$work"
[ "$( cd "$TMP/wt" && git rev-parse claude/fix-the-parser-twice )" = "$( cd "$TMP/up" && git rev-parse claude/fix-the-parser-twice )" ] \
  && ok "and that local branch moves to the pushed claim" || bad "and that local branch moves to the pushed claim"

mkrepo; issue "$OPEN"
export GH_PR_EXISTS=1; out=$(claim 42); unset GH_PR_EXISTS
case "$out" in *"claimed #42"*"#7"*) ok "an issue attaches to a branch's existing PR" ;;
  *) bad "an issue attaches to a branch's existing PR" "$out" ;; esac
if grep -q 'pr create' "$CALLS" || ( cd "$TMP/up" && git rev-parse --verify --quiet claude/fix-the-parser-twice >/dev/null ); then
  bad "and opens no PR and pushes nothing" "$(cat "$CALLS")"
else ok "and opens no PR and pushes nothing"; fi

mkrepo; issue '{"number":42,"title":"Fix the parser, twice","state":"OPEN","labels":[{"name":"claimed"}]}'
out=$(claim 42)
case "$out" in *"already claimed"*) ok "a second claim reports, does not repeat" ;; *) bad "second claim reports" "$out" ;; esac
[ "$(rc_of backlog-claim 42)" -eq 0 ] && ok "and exits 0, so a loop is not trained to ignore it" \
  || bad "second claim exits 0"
if grep -q 'pr create' "$CALLS"; then bad "second claim opened another PR" "$(cat "$CALLS")"
else ok "no second pull request"; fi
if grep -q 'issue comment' "$CALLS"; then bad "second claim commented again" "$(cat "$CALLS")"
else ok "no second comment"; fi

mkrepo; issue '{"number":42,"title":"Big one","state":"OPEN","labels":[{"name":"size-l"}]}'
[ "$(rc_of backlog-claim 42)" -eq 1 ] && ok "size-l is refused" || bad "size-l refused"
case "$(claim 42)" in *--force*) ok "and names --force" ;; *) bad "names --force" ;; esac
if [ -s "$CALLS" ] && grep -q 'pr create\|add-label' "$CALLS"; then
  bad "size-l refusal still wrote something" "$(cat "$CALLS")"
else ok "and wrote nothing"; fi
mkrepo; issue '{"number":42,"title":"Big one","state":"OPEN","labels":[{"name":"size-l"}]}'
[ "$(rc_of backlog-claim 42 --force)" -eq 0 ] && ok "--force claims it anyway" || bad "--force works"

mkrepo; issue '{"number":42,"title":"Waiting","state":"OPEN","labels":[{"name":"needs-human"}]}'
[ "$(rc_of backlog-claim 42)" -eq 1 ] && ok "needs-human is refused" || bad "needs-human refused"

mkrepo; issue '{"number":42,"title":"Done","state":"CLOSED","labels":[]}'
[ "$(rc_of backlog-claim 42)" -eq 1 ] && ok "a closed issue is refused" || bad "closed refused"

mkrepo; issue 'not json at all'
[ "$(rc_of backlog-claim 42)" -eq 2 ] && ok "unparseable issue -> 2, never a silent claim" || bad "unparseable -> 2"
mkrepo; issue '{}'
[ "$(rc_of backlog-claim 42)" -eq 2 ] && ok "an issue with no title -> 2" || bad "no title -> 2"

mkrepo; issue "$OPEN"
[ "$(rc_of backlog-claim)" -eq 2 ]         && ok "no issue number -> 2"     || bad "no number -> 2"
[ "$(rc_of backlog-claim abc)" -eq 2 ]     && ok "a non-number -> 2"        || bad "non-number -> 2"
[ "$(rc_of backlog-claim 42 --nope)" -eq 2 ] && ok "unknown option -> 2"    || bad "unknown option -> 2"

mkrepo; issue "$OPEN"
out=$(claim 42 --dry-run)
case "$out" in *"would claim"*) ok "--dry-run says what would happen" ;; *) bad "--dry-run" "$out" ;; esac
if [ -s "$CALLS" ]; then bad "--dry-run called gh" "$(cat "$CALLS")"; else ok "and calls nothing"; fi
if ( cd "$TMP/wt" && git rev-parse --verify --quiet claude/fix-the-parser-twice >/dev/null ); then
  bad "--dry-run created a branch"
else ok "and creates no branch"; fi

mkrepo; issue '{"number":42,"title":"x","state":"OPEN","labels":[{"name":"claimed"}]}'
[ "$(rc_of backlog-release 42 --reason "blocked on DNS")" -eq 0 ] && ok "releases a claimed issue" || bad "release works"
if grep -q 'issue edit .*--remove-label claimed' "$CALLS"; then ok "removes the claimed label"
else bad "removes label" "$(cat "$CALLS")"; fi
c_line=$(grep -n 'issue comment' "$CALLS" | head -1 | cut -d: -f1)
r_line=$(grep -n 'remove-label' "$CALLS" | head -1 | cut -d: -f1)
if [ -n "$c_line" ] && [ -n "$r_line" ] && [ "$c_line" -lt "$r_line" ]; then
  ok "comments BEFORE unlabelling, so the reason cannot be lost"
else bad "comment before unlabel" "comment=$c_line remove=$r_line"; fi

mkrepo; issue '{"number":42,"title":"x","state":"OPEN","labels":[{"name":"claimed"}]}'
[ "$(rc_of backlog-release 42)" -eq 2 ] && ok "release without --reason -> 2" || bad "reason required"
case "$(release 42)" in *reason*) ok "and says why it matters" ;; *) bad "explains --reason" ;; esac

mkrepo; issue '{"number":42,"title":"x","state":"OPEN","labels":[]}'
[ "$(rc_of backlog-release 42 --reason y)" -eq 1 ] && ok "releasing an unclaimed issue -> 1" || bad "unclaimed -> 1"

for b in backlog-claim backlog-release; do
  [ "$(rc_of $b --help)" -eq 0 ] && ok "$b --help -> 0" || bad "$b --help"
done

# A --repo that differs from the checkout's push remote is refused.
mkrepo; issue "$OPEN"
out=$(claim 42 --repo someone/else)
# The message must name both repositories.
case "$out" in
  *"--repo is 'someone/else'"*"this checkout pushes to"*)
    ok "a --repo that is not this checkout is refused, naming both" ;;
  *) bad "mismatched --repo refused" "$out" ;;
esac
[ "$(rc_of backlog-claim 42 --repo someone/else)" -eq 2 ] \
  && ok "and exits 2, not a half-done claim" || bad "mismatch exit code"

mkrepo; issue "$OPEN"
claim 42 --repo someone/else >/dev/null 2>&1
pushed=$( cd "$TMP/up" && git for-each-ref --format='%(refname:short)' refs/heads | grep -c claude/ || true )
[ "$pushed" -eq 0 ] && ok "and pushes nothing to the ambient origin" \
  || bad "branch reached the wrong origin" "$pushed branch(es)"
: > "$CALLS"; claim 42 --repo someone/else >/dev/null 2>&1
[ ! -s "$CALLS" ] && ok "and makes no tracker call either" || bad "tracker called before refusing" "$(head -1 "$CALLS")"

# --dry-run keeps these real hosts from being pushed to.
# Match "would claim" so that empty output cannot pass.
accepts() {  # accepts <label> <remote-url> <--repo value>
  mkrepo; issue "$OPEN"
  ( cd "$TMP/wt" && git remote set-url origin "$2" ) 2>/dev/null
  _o=$(claim 42 --repo "$3" --dry-run 2>&1)
  case "$_o" in
    *"this checkout pushes to"*) bad "$1" "refused: $_o" ;;
    *"would claim #42"*) ok "$1" ;;
    *) bad "$1" "no claim and no refusal -- did it run? [$_o]" ;;
  esac
}
accepts "an https remote matching --repo is accepted" "https://github.com/owner/name.git" owner/name
accepts "an ssh remote matching --repo is accepted"   "git@github.com:owner/name.git"      owner/name
# Nested paths break a basename comparison.
accepts "a nested group path matching --repo is accepted" "https://gitlab.com/group/sub/proj.git" group/sub/proj
accepts "a sub-path install matching --repo is accepted" "https://git.example.com/sub/owner/name.git" owner/name

mkrepo; issue "$OPEN"
( cd "$TMP/wt" && git remote set-url origin "https://git.example.com/sub/owner/name.git" ) 2>/dev/null
case "$(claim 42 --repo ner/name --dry-run 2>&1)" in
  *"this checkout pushes to"*) ok "a --repo matching only part of a path segment is refused" ;;
  *) bad "a --repo matching only part of a path segment is refused" ;;
esac

mkrepo; issue "$OPEN"
out=$(claim 42 --dry-run 2>&1)
case "$out" in
  *"this checkout pushes to"*) bad "no --repo must not be refused" "$out" ;;
  *"would claim #42"*) ok "with no --repo the cwd remains the destination" ;;
  *) bad "with no --repo the cwd remains the destination" "did it run? [$out]" ;;
esac

# A failed PR lookup must not be read as "no PR".
mkrepo; issue "$OPEN"
export GH_PR_LIST_FAIL=1
out=$(claim 42); r=$?
unset GH_PR_LIST_FAIL
[ "$r" -eq 2 ] && ok "a PR lookup that fails exits 2" || bad "failed lookup -> 2" "rc=$r $out"
case "$out" in *"could not ask"*) ok "and says the lookup failed, not the create" ;;
  *) bad "names the lookup" "$out" ;; esac
if grep -q "pr create" "$CALLS"; then bad "a failed lookup went on to open a PR" "$(cat "$CALLS")"
else ok "and never goes on to open a PR"; fi
case "$out" in *"HTTP 502"*) ok "a failed lookup shows the backend's own words" ;;
  *) bad "a failed lookup shows the backend's own words" "$out" ;; esac

mkrepo; issue "$OPEN"
export GH_PR_CREATE_FAIL=1
out=$(claim 42); r=$?
unset GH_PR_CREATE_FAIL
case "$out" in *"draft PR was not created"*"head branch not found"*)
    ok "a failed PR create shows the backend's own words" ;;
  *) bad "a failed PR create shows the backend's own words" "rc=$r $out" ;; esac

echo "---"
if [ "$fails" -eq 0 ]; then echo "$ran passed"; else echo "$fails of $ran failed"; fi
exit $([ "$fails" -eq 0 ] && echo 0 || echo 1)
