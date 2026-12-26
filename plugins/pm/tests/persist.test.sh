#!/bin/sh
# A question is written to disk before it is filed, so a failed or missing gh cannot lose it.
#
# sh plugins/pm/tests/persist.test.sh

set -u
HERE=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
BIN=$HERE/../bin
TMP=${TMPDIR:-/tmp}/persist-test.$$
mkdir -p "$TMP/bin" "$TMP/notes"
trap 'rm -rf "$TMP"' EXIT INT TERM

export CLAUDE_QUESTIONS_DIR=$TMP/notes
export CLAUDE_CODE_SESSION_ID=sess-test
export HOME=$TMP

# Match notes with find so the directory layout can change.
notefiles() { find "$CLAUDE_QUESTIONS_DIR" -name '*.md' -type f 2>/dev/null; }
ingrep() { find "$CLAUDE_QUESTIONS_DIR" -name '*.md' -type f -exec grep -q "$1" {} + 2>/dev/null; }

fails=0 ran=0
ok()  { ran=$((ran+1)); printf 'ok   %s\n' "$1"; }
bad() { ran=$((ran+1)); fails=$((fails+1)); printf 'FAIL %s\n' "$1"; [ -n "${2:-}" ] && printf '       %s\n' "$2"
        # Return 0 so that `cond && bad x || ok x` never runs both branches.
        return 0; }
rc_is(){ if [ "$2" -eq "$3" ]; then ok "$1"; else bad "$1" "exit $2, wanted $3"; fi; }
notes() { notefiles | wc -l | tr -d ' '; }
reset() { rm -rf "$CLAUDE_QUESTIONS_DIR"; mkdir -p "$CLAUDE_QUESTIONS_DIR"; }

gh_ok()      { printf '#!/bin/sh\n[ "$1" = "label" ] && exit 0\necho "https://github.com/o/r/issues/42"\n' > "$TMP/bin/gh"; chmod +x "$TMP/bin/gh"; }
# Like gh_ok but records its arguments.
GH_ARGS=$TMP/gh-args
gh_rec()     { printf '#!/bin/sh\nprintf "%%s\\n" "$*" >> "$GH_ARGS"\n[ "$1" = "label" ] && exit 0\necho "https://github.com/o/r/issues/42"\n' > "$TMP/bin/gh"; chmod +x "$TMP/bin/gh"; }
export GH_ARGS
gh_fail()    { printf '#!/bin/sh\n[ "$1" = "label" ] && exit 0\nexit 1\n' > "$TMP/bin/gh"; chmod +x "$TMP/bin/gh"; }
gh_silent()  { printf '#!/bin/sh\nexit 0\n' > "$TMP/bin/gh"; chmod +x "$TMP/bin/gh"; }
gh_absent()  { rm -f "$TMP/bin/gh"; }

# Scripts need normal utilities, so prepend to PATH and hide only gh.
. "$HERE/lib/gh-free.sh"
PATH=$(gh_free_path "$TMP/nogh"); export PATH
call() { cmd=$1; shift; PATH="$TMP/bin:$PATH" sh "$BIN/$cmd" "$@"; }
# A task requires the three ordering axes.
AX="--priority med --urgency low --size s"

reset; gh_absent
call file-issue task "Retry logic is missing" $AX --body "found while fixing #12" >/dev/null 2>&1
rc_is "no gh -> exit 3, not a silent success" $? 3
[ "$(notes)" = "1" ] && ok "and the note exists" || bad "and the note exists" "$(notes) notes"
if ingrep '^- filed: no$'; then ok "marked unsent"; else bad "marked unsent"; fi
if ingrep 'found while fixing #12'; then ok "body preserved"; else bad "body preserved"; fi
out=$(call file-issue task "T2" $AX --body b 2>&1 >/dev/null)
case "$out" in *"kept on disk"*) ok "message names the file" ;; *) bad "message names the file" "$out" ;; esac

reset; gh_fail
call file-issue task "Server rejects it" $AX --body b >/dev/null 2>&1
rc_is "gh failing -> exit 3" $? 3
[ "$(notes)" = "1" ] && ok "note still written" || bad "note still written"

# A silent gh is not success, since there is no URL to record.
reset; gh_silent
call file-issue task "Quiet gh" $AX --body b >/dev/null 2>&1
rc_is "gh returning no URL -> exit 3" $? 3
if ingrep '^- filed: no$'; then ok "and stays unsent"; else bad "and stays unsent"; fi

reset; gh_ok
url=$(call file-issue task "It works" $AX --body b 2>/dev/null); rc=$?
rc_is "gh ok -> exit 0" "$rc" 0
[ "$url" = "https://github.com/o/r/issues/42" ] && ok "prints the URL" || bad "prints the URL" "$url"
if ingrep '^- filed: https://github.com/o/r/issues/42$'
then ok "note records where it went"; else bad "note records where it went"; fi

reset; gh_absent
call ask-async "Keep invoice numbers?" --blocked-on access --context "delete path" --assume "keep them" >/dev/null 2>&1
rc_is "ask-async, no gh -> exit 3" $? 3
[ "$(notes)" = "1" ] && ok "ask-async persists too" || bad "ask-async persists too"
out=$(call ask-async "Q2" --blocked-on access --context c --assume a 2>&1 >/dev/null)
case "$out" in *"proceeding on the stated assumption"*) ok "and says work continues" ;;
  *) bad "and says work continues" "$out" ;; esac

reset; gh_ok
call file-issue task "Dry" $AX --body b --dry-run >/dev/null 2>&1
[ "$(notes)" = "0" ] && ok "dry-run writes no note" || bad "dry-run writes no note"

reset; gh_absent
call file-issue task "Unsent one" $AX --body b >/dev/null 2>&1
call questions list >/dev/null 2>&1
rc_is "list exits 1 while anything is unsent" $? 1
out=$(call questions list 2>&1)
case "$out" in *"[unsent]"*) ok "and marks it [unsent]" ;; *) bad "and marks it [unsent]" "$out" ;; esac
case "$out" in *"questions sync"*) ok "and names the fix" ;; *) bad "and names the fix" ;; esac

gh_ok
call questions sync >/dev/null 2>&1
rc_is "sync exits 0 when everything went" $? 0
[ "$(notes)" = "1" ] && ok "sync does not breed duplicate notes" \
  || bad "sync does not breed duplicate notes" "$(notes) notes — NO_PERSIST not honoured"
if ingrep '^- filed: https://'; then ok "and marks the original filed"
else bad "and marks the original filed"; fi
out=$(call questions list 2>&1)
case "$out" in *"[unsent]"*) bad "nothing is unsent after sync" "$out" ;; *) ok "nothing is unsent after sync" ;; esac

reset; gh_absent
call questions sync >/dev/null 2>&1
rc_is "sync without gh -> exit 1" $? 1

# A replayed note must keep its axes.
rm -rf "$TMP/notes"; gh_absent
call file-issue task "Axed note" --priority high --urgency low --size s --severity security --body b >/dev/null 2>&1
note=$(find "$TMP/notes" -name '*.md' 2>/dev/null | head -1)
if [ -n "$note" ]; then
  for pair in "priority: high" "urgency: low" "size: s" "severity: security"; do
    if grep -q -- "- $pair" "$note"; then ok "note records $pair"
    else bad "note records $pair" "$(cat "$note")"; fi
  done
  : > "$GH_ARGS"; gh_rec
  out=$(call questions sync 2>&1)
  case "$out" in *sent*) ok "sync re-files the note" ;; *) bad "sync re-files the note" "$out" ;; esac
  create=$(grep '^issue create' "$TMP/gh-args" 2>/dev/null | head -1)
  case "$create" in *"--label priority-high"*) ok "and replays priority-high" ;;
    *) bad "replays the axes on sync" "$create" ;; esac
  case "$create" in *"--label security"*) ok "and replays the severity" ;;
    *) bad "replays the severity" "$create" ;; esac
  case "$create" in *"- priority: high"*) bad "note metadata leaked into the body" "$create" ;;
    *) ok "and the metadata stayed out of the body" ;; esac
else
  bad "a note was written for the axed task"
fi

# A title or directory with spaces must not split one note into several.
reset; gh_absent
call ask-async "a title with spaces here" --blocked-on access \
  --context ctx --option "A|why" --assume "A meanwhile" >/dev/null 2>&1

n=$(find "$CLAUDE_QUESTIONS_DIR" -name '*.md' 2>/dev/null | wc -l)
[ "$n" -eq 1 ] && ok "one filing writes exactly one note" || bad "note count" "wrote $n"

spaced=$(find "$CLAUDE_QUESTIONS_DIR" -name '* *' 2>/dev/null | wc -l)
[ "$spaced" -eq 0 ] && ok "the filename carries no spaces" \
  || bad "spaces in filename" "$(find "$CLAUDE_QUESTIONS_DIR" -name '* *' | head -1)"

out=$(PATH="$TMP/bin:$PATH" sh "$BIN/questions" 2>&1)
listed=$(printf '%s' "$out" | grep -cE '^\s+q-[0-9]+' || true)
[ "$listed" -eq 1 ] && ok "questions lists exactly one entry" || bad "listing count" "listed $listed"

id=$(printf '%s' "$out" | grep -oE 'q-[0-9]+' | head -1)
[ -n "$id" ] && ok "the entry carries an id" || bad "empty id" "$out"

if [ -n "$id" ]; then
  PATH="$TMP/bin:$PATH" sh "$BIN/questions" close "$id" --reason superseded >/dev/null 2>&1 \
    && ok "closing by that id succeeds" || bad "close by id failed" "$id"
fi

# A spaced directory reproduces the splitting on every platform.
SPACED="$TMP/dir with spaces/notes"
rm -rf "$SPACED"; mkdir -p "$SPACED"
( CLAUDE_QUESTIONS_DIR="$SPACED"; export CLAUDE_QUESTIONS_DIR
  PATH="$TMP/bin:$PATH" sh "$BIN/ask-async" "plain title" --blocked-on access \
    --context ctx --option "A|why" --assume "A meanwhile" >/dev/null 2>&1 )
files=$(find "$SPACED" -name '*.md' 2>/dev/null | wc -l)
[ "$files" -eq 1 ] && ok "one note written under a spaced directory" || bad "spaced dir note count" "$files"

out=$( CLAUDE_QUESTIONS_DIR="$SPACED"; export CLAUDE_QUESTIONS_DIR
       PATH="$TMP/bin:$PATH" sh "$BIN/questions" 2>&1 )
listed=$(printf '%s' "$out" | grep -cE '^\s+q-[0-9]+' || true)
[ "$listed" -eq 1 ] && ok "a spaced directory lists one entry, not several" \
  || bad "spaced dir listing" "listed $listed from 1 file"

id=$(printf '%s' "$out" | grep -oE 'q-[0-9]+' | head -1)
[ -n "$id" ] && ok "and its id is not empty" || bad "spaced dir empty id" "$out"

# sync must file to the repo recorded in the note, not the current directory's.
reset; gh_absent
SYNCA="$TMP/repoA"; rm -rf "$SYNCA"; mkdir -p "$SYNCA"
( cd "$SYNCA" && git init -q . && git remote add origin https://github.com/acme/repo-A.git ) 2>/dev/null
( cd "$SYNCA" && CLAUDE_QUESTIONS_DIR="$CLAUDE_QUESTIONS_DIR" PATH="$TMP/bin:$PATH" \
  sh "$BIN/file-issue" task "Fix the widget" $AX --body b ) >/dev/null 2>&1
if ingrep '^- repo: https://github.com/acme/repo-A.git$'; then ok "the note records the repo it was filed from"
else bad "note records repo" "$(grep -h '^- repo' "$CLAUDE_QUESTIONS_DIR"/*/*.md 2>/dev/null | head -1)"; fi

SYNCB="$TMP/repoB"; rm -rf "$SYNCB"; mkdir -p "$SYNCB"
( cd "$SYNCB" && git init -q . && git remote add origin https://github.com/acme/repo-B.git ) 2>/dev/null
gh_rec; : > "$GH_ARGS"
( cd "$SYNCB" && CLAUDE_QUESTIONS_DIR="$CLAUDE_QUESTIONS_DIR" PATH="$TMP/bin:$PATH" \
  sh "$BIN/questions" sync ) >/dev/null 2>&1
case "$(cat "$GH_ARGS" 2>/dev/null)" in
  *"--repo acme/repo-A"*) ok "sync sends it to the recorded repo, not the cwd" ;;
  *) bad "sync uses the recorded repo" "argv: $(head -1 "$GH_ARGS" 2>/dev/null)" ;;
esac

# An explicit --repo still wins.
reset; gh_absent
( cd "$SYNCA" && CLAUDE_QUESTIONS_DIR="$CLAUDE_QUESTIONS_DIR" PATH="$TMP/bin:$PATH" \
  sh "$BIN/file-issue" task "Fix the widget" $AX --body b ) >/dev/null 2>&1
gh_rec; : > "$GH_ARGS"
( cd "$SYNCB" && CLAUDE_QUESTIONS_DIR="$CLAUDE_QUESTIONS_DIR" PATH="$TMP/bin:$PATH" \
  sh "$BIN/questions" sync --repo owner/explicit ) >/dev/null 2>&1
case "$(cat "$GH_ARGS" 2>/dev/null)" in
  *"--repo owner/explicit"*) ok "an explicit --repo still overrides the note" ;;
  *) bad "--repo overrides the note" "argv: $(head -1 "$GH_ARGS" 2>/dev/null)" ;;
esac

# A local-path remote is not a repo name, so fall back to the cwd.
reset; gh_absent
SYNCL="$TMP/repoLocal"; rm -rf "$SYNCL"; mkdir -p "$SYNCL"
( cd "$SYNCL" && git init -q . && git remote add origin "$TMP/some-bare-repo" ) 2>/dev/null
( cd "$SYNCL" && CLAUDE_QUESTIONS_DIR="$CLAUDE_QUESTIONS_DIR" PATH="$TMP/bin:$PATH" \
  sh "$BIN/file-issue" task "Local remote" $AX --body b ) >/dev/null 2>&1
gh_rec; : > "$GH_ARGS"
( cd "$SYNCB" && CLAUDE_QUESTIONS_DIR="$CLAUDE_QUESTIONS_DIR" PATH="$TMP/bin:$PATH" \
  sh "$BIN/questions" sync ) >/dev/null 2>&1
case "$(cat "$GH_ARGS" 2>/dev/null)" in
  *--repo\ /*) bad "a filesystem path must not be passed as --repo" "argv: $(head -1 "$GH_ARGS" 2>/dev/null)" ;;
  *) ok "a local-path remote is not passed as a repository name" ;;
esac

reset; gh_absent
( cd "$TMP" && CLAUDE_QUESTIONS_DIR="$CLAUDE_QUESTIONS_DIR" PATH="$TMP/bin:$PATH" \
  sh "$BIN/file-issue" task "No remote here" $AX --body b ) >/dev/null 2>&1
gh_rec; : > "$GH_ARGS"
( cd "$SYNCB" && CLAUDE_QUESTIONS_DIR="$CLAUDE_QUESTIONS_DIR" PATH="$TMP/bin:$PATH" \
  sh "$BIN/questions" sync ) >/dev/null 2>&1
case "$(cat "$GH_ARGS" 2>/dev/null)" in
  *--repo*) bad "a note with no repo must not gain one" "argv: $(head -1 "$GH_ARGS" 2>/dev/null)" ;;
  *) ok "a note with no recorded repo is unchanged" ;;
esac

# Without a session id the note is still written, but must say it is unscoped.
reset; gh_absent
out=$( CLAUDE_CODE_SESSION_ID= CLAUDE_SESSION_ID= PATH="$TMP/bin:$PATH" \
       sh "$BIN/file-issue" task "Unscoped one" $AX --body b 2>&1 )
[ "$(notes)" = "1" ] && ok "an unsessioned filing still writes the note" || bad "unsessioned note written"
if printf '%s' "$out" | grep -q 'unscoped and shared'
then ok "and warns that it is unscoped"
else bad "warns when unscoped" "[$out]"; fi
if ingrep '^- session: unsessioned$'; then ok "the note records that it has no session" \
  else bad "note records unsessioned"; fi

# A normal filing stays quiet.
reset; gh_absent
out=$( CLAUDE_CODE_SESSION_ID=sess-real PATH="$TMP/bin:$PATH" \
       sh "$BIN/file-issue" task "Scoped one" $AX --body b 2>&1 )
case "$out" in
  *unscoped*) bad "a scoped filing must not warn" "$out" ;;
  *) ok "a filing with a session id says nothing extra" ;;
esac

reset
mkdir -p "$CLAUDE_QUESTIONS_DIR/unsessioned"
printf '# Someone else\n\n- id: q-99999\n- kind: question\n- status: open\n- asked: 2026-01-01T00:00:00Z\n- session: unsessioned\n- filed: no\n\n---\n\nbody\n' \
  > "$CLAUDE_QUESTIONS_DIR/unsessioned/2026-01-01-someone-else-q-99999.md"
out=$( CLAUDE_CODE_SESSION_ID= CLAUDE_SESSION_ID= PATH="$TMP/bin:$PATH" \
       sh "$HERE/../hooks/remind-open-questions" 2>&1 </dev/null )
case "$out" in
  *q-99999*)
    if printf '%s' "$out" | grep -q 'no session id'
    then ok "the reminder marks unscoped questions as shared"
    else bad "reminder marks unscoped questions" "$out"; fi ;;
  *) bad "the reminder did not list the shared question at all" "$out" ;;
esac

# Short ids must not collide, and an ambiguous id must be refused.
# q_newid is not otherwise in scope here.
( . "$HERE/../lib/persist.sh" && command -v q_newid >/dev/null ) \
  || bad "persist.sh defines q_newid" "cannot source it"
. "$HERE/../lib/persist.sh"

ids=$TMP/ids
: > "$ids"
i=0
while [ $i -lt 400 ]; do q_newid >> "$ids"; echo >> "$ids"; i=$((i + 1)); done
minted=$(wc -l < "$ids" | tr -d ' ')
distinct=$(sort -u "$ids" | wc -l | tr -d ' ')
# A wide id space keeps collisions among 400 draws well under 10.
dupes=$((minted - distinct))
[ "$dupes" -lt 10 ] && ok "400 ids collide rarely ($dupes)" \
                    || bad "400 ids collide rarely" "$dupes collisions in $minted"

# The trailing digits must vary.
endings=$(sed 's/.*\(..\)$/\1/' "$ids" | sort -u | wc -l | tr -d ' ')
[ "$endings" -gt 50 ] && ok "the trailing digits vary ($endings of 100 seen)" \
                      || bad "the trailing digits vary" "only $endings distinct endings"

badshape=$(grep -cv '^q-[0-9][0-9][0-9][0-9][0-9]$' "$ids" || true)
[ "$badshape" -eq 0 ] && ok "every id is q- plus exactly five digits" \
                      || bad "id shape" "$badshape malformed"

reset
D1=$CLAUDE_QUESTIONS_DIR/sess-aaa; D2=$CLAUDE_QUESTIONS_DIR/sess-zzz
mkdir -p "$D1" "$D2"
mknote() { printf '# %s\n\n- id: %s\n- kind: task\n- status: open\n- filed: no\n\n---\n\nbody\n' "$2" "$3" > "$1"; }
mknote "$D1/2026-01-01-one-q-11111.md" "note one" q-11111
mknote "$D2/2026-01-02-two-q-11111.md" "note two" q-11111
mknote "$D1/2026-01-03-solo-q-22222.md" "solo"    q-22222

q() { PATH="$TMP/bin:$PATH" sh "$BIN/questions" "$@" 2>&1; }

out=$(q show q-11111); rc=$?
case "$out" in *"ambiguous"*) ok "a duplicated id is reported, not guessed" ;;
               *) bad "a duplicated id is reported, not guessed" "[$out]" ;; esac
[ "$rc" -eq 2 ] && ok "and exits 2" || bad "and exits 2" "exit $rc"
case "$out" in *sess-aaa*) case "$out" in *sess-zzz*) ok "both notes are named" ;;
                  *) bad "both notes are named" "[$out]" ;; esac ;;
               *) bad "both notes are named" "[$out]" ;; esac
case "$out" in *"2 notes carry it"*) ok "the count matches what is listed" ;;
               *) bad "the count matches what is listed" "[$out]" ;; esac

# The qualified form must resolve to the right note.
out=$(q show sess-aaa/q-11111); rc=$?
case "$out" in *"note one"*) ok "a UUID-qualified id resolves" ;;
               *) bad "a UUID-qualified id resolves" "[$out]" ;; esac
[ "$rc" -eq 0 ] && ok "and exits 0" || bad "and exits 0" "exit $rc"
out=$(q show sess-zzz/q-11111)
case "$out" in *"note two"*) ok "and the other session gets the other note" ;;
               *) bad "and the other session gets the other note" "[$out]" ;; esac
# The display name must work too.
printf 'grafana-alerts\n' > "$D2/.name"
out=$(q show grafana-alerts/q-11111)
case "$out" in *"note two"*) ok "a display-name-qualified id resolves" ;;
               *) bad "a display-name-qualified id resolves" "[$out]" ;; esac
rm -f "$D2/.name"

out=$(q show sess-zzz/q-22222 2>&1); rc=$?
case "$out" in *"no note with id"*) ok "wrong session for a real id is missing" ;;
               *) bad "wrong session for a real id is missing" "[$out]" ;; esac
[ "$rc" -eq 2 ] && ok "and exits 2" || bad "and exits 2" "exit $rc"
out=$(q show q-11111 2>&1)
case "$out" in *"<session>/q-11111"*) ok "the refusal names the working form" ;;
               *) bad "the refusal names the working form" "[$out]" ;; esac
# A separate pair, so the ambiguous-close case below still has two open notes.
mknote "$D1/2026-01-04-three-q-33333.md" "note three" q-33333
mknote "$D2/2026-01-05-four-q-33333.md"  "note four"  q-33333
q close sess-aaa/q-33333 --reason superseded >/dev/null 2>&1
[ "$(sed -n 's/^- status: //p' "$D1/2026-01-04-three-q-33333.md")" = closed ] \
  && ok "close accepts a qualified id" \
  || bad "close accepts a qualified id" "note three still open"
[ "$(sed -n 's/^- status: //p' "$D2/2026-01-05-four-q-33333.md")" = open ] \
  && ok "and left the other session alone" \
  || bad "and left the other session alone" "note four was modified"

out=$(q show q-22222); rc=$?
case "$out" in *solo*) ok "a unique id still resolves" ;;
               *) bad "a unique id still resolves" "[$out]" ;; esac
[ "$rc" -eq 0 ] && ok "and exits 0" || bad "and exits 0" "exit $rc"

out=$(q show q-99999); rc=$?
case "$out" in *"no note with id"*) ok "a missing id says missing, not ambiguous" ;;
               *) bad "a missing id says missing, not ambiguous" "[$out]" ;; esac

out=$(q close q-11111 --reason superseded); rc=$?
case "$out" in *"ambiguous"*) ok "close refuses an ambiguous id" ;;
               *) bad "close refuses an ambiguous id" "[$out]" ;; esac
[ "$(sed -n 's/^- status: //p' "$D1/2026-01-01-one-q-11111.md")" = open ] \
  && ok "and neither note was touched" \
  || bad "and neither note was touched" "note one was modified"

# A task that waits on a person needs --needs-human.
reset; : > "$GH_ARGS"; gh_rec
call file-issue task "Pick a surface" $AX --needs-human --body "a comparison table" >/dev/null 2>&1
create=$(grep '^issue create' "$GH_ARGS" 2>/dev/null | head -1)
case "$create" in *"--label needs-human"*) ok "--needs-human labels the task needs-human" ;;
  *) bad "--needs-human labels the task needs-human" "$create" ;; esac
case "$create" in *"--label task"*) ok "and it is still a task" ;;
  *) bad "and it is still a task" "$create" ;; esac
case "$create" in *"--label priority-med"*) ok "and still carries the axes" ;;
  *) bad "and still carries the axes" "$create" ;; esac

reset; : > "$GH_ARGS"; gh_rec
call file-issue task "Ordinary work" $AX --body b >/dev/null 2>&1
create=$(grep '^issue create' "$GH_ARGS" 2>/dev/null | head -1)
case "$create" in *needs-human*) bad "without the flag a task is not needs-human" "$create" ;;
  *) ok "without the flag a task is not needs-human" ;; esac

reset; gh_absent
call file-issue task "Offline decision" $AX --needs-human --body b >/dev/null 2>&1
if ingrep '^- needs-human: yes$'; then ok "the note records needs-human"
else bad "the note records needs-human" "$(find "$TMP/notes" -name '*.md' -exec cat {} + 2>/dev/null)"; fi
: > "$GH_ARGS"; gh_rec
call questions sync >/dev/null 2>&1
create=$(grep '^issue create' "$GH_ARGS" 2>/dev/null | head -1)
case "$create" in *"--label needs-human"*) ok "sync replays needs-human" ;;
  *) bad "sync replays needs-human" "$create" ;; esac

echo "---"
if [ "$fails" -eq 0 ]; then echo "$ran passed"; else echo "$fails of $ran failed"; fi
exit $([ "$fails" -eq 0 ] && echo 0 || echo 1)
