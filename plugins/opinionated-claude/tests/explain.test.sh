#!/bin/sh
# Tests how much text a block prints: full rationale once per session and hook, short form after.
#
#   sh plugins/opinionated-claude/tests/explain.test.sh

set -u
HERE=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
HOOK=$HERE/../hooks/no-announced-work
REFS=$HERE/../hooks/no-bare-refs
TMP=${TMPDIR:-/tmp}/explain-test.$$
mkdir -p "$TMP"
trap 'rm -rf "$TMP"' EXIT INT TERM
command -v jq >/dev/null 2>&1 || { echo "explain.test: jq required" >&2; exit 1; }

fails=0 ran=0
ok()  { ran=$((ran+1)); printf 'ok   %s\n' "$1"; }
bad() { ran=$((ran+1)); fails=$((fails+1)); printf 'FAIL %s\n' "$1"
        [ -n "${2:-}" ] && printf '       %s\n' "$2"; return 0; }

CLAUDE_HOOK_STATE_DIR=$TMP/explained; export CLAUDE_HOOK_STATE_DIR

# A session is its transcript path, so a second session needs a second file.
session() {
  printf '%s' "$2" | jq -Rs '{type:"assistant",message:{content:[{type:"text",text:.}]}}' \
    > "$TMP/$1.jsonl"
}

# block <hook> <session-file> -> stderr, with the exit code on the last line.
block() {
  _out=$(printf '{"transcript_path":"%s","stop_hook_active":false}' "$TMP/$2.jsonl" \
           | sh "$1" 2>&1 >/dev/null; echo "rc=$?")
  printf '%s' "$_out"
}

lines() { printf '%s\n' "$1" | wc -l | tr -d ' '; }

ANNOUNCE="That is the conflict.

I'll rebase onto main and push."

session s1 "$ANNOUNCE"
session s2 "$ANNOUNCE"

first=$(block "$HOOK" s1)
case "$first" in *"Nothing will resume this turn"*) ok "the first block prints the rationale" ;;
                 *) bad "the first block prints the rationale" "$first" ;; esac
case "$first" in *rc=2*) ok "and still blocks" ;; *) bad "and still blocks" "$first" ;; esac

second=$(block "$HOOK" s1)
case "$second" in *"Nothing will resume this turn"*)
    bad "a repeat drops the rationale" "still printed in full" ;;
  *) ok "a repeat drops the rationale" ;; esac
case "$second" in *rc=2*) ok "a repeat still blocks" ;; *) bad "a repeat still blocks" "$second" ;; esac

n1=$(lines "$first"); n2=$(lines "$second")
[ "$n2" -lt 6 ] && ok "a repeat is under six lines ($n2)" \
                || bad "a repeat is under six lines" "$n2 lines"
[ "$n1" -gt "$n2" ] && ok "and shorter than the first ($n1 -> $n2)" \
                    || bad "and shorter than the first" "$n1 -> $n2"

case "$second" in *no-announced-work*) ok "the short form names the rule" ;;
                  *) bad "the short form names the rule" "$second" ;; esac
case "$second" in *"i'll"*) ok "and quotes what tripped it" ;;
                  *) bad "and quotes what tripped it" "$second" ;; esac
case "$second" in *"say what you did"*) ok "and names the fix" ;;
                  *) bad "and names the fix" "$second" ;; esac

case "$second" in *CLAUDE_ALLOW_ASKING=1*) ok "and names the escape" ;;
                  *) bad "and names the escape" "$second" ;; esac
case "$second" in *CLAUDE_HOOK_VERBOSE=1*) ok "and how to get the long form back" ;;
                  *) bad "and how to get the long form back" "$second" ;; esac

other=$(block "$HOOK" s2)
case "$other" in *"Nothing will resume this turn"*) ok "a different session is taught too" ;;
                 *) bad "a different session is taught too" "$other" ;; esac

session r1 "Filed #64, then #65."
r=$(block "$REFS" r1)
case "$r" in *"A reader cannot tell"*) ok "each hook explains itself once" ;;
             *) bad "each hook explains itself once" "$r" ;; esac

# After a compaction the model may see only the short form, so each fix line must stand alone.
short() { block "$1" "$2" >/dev/null; block "$1" "$2"; }

a=$(short "$HOOK" s1)
case "$a" in *"Nothing resumes this turn"*)
    ok "short form: says why deferring fails" ;;
  *) bad "short form: says why deferring fails" "$a" ;; esac
case "$a" in *HUMAN*) ok "short form: and what not to over-correct" ;;
             *) bad "short form: and what not to over-correct" "$a" ;; esac

session p1 "Want me to open a PR?"
p=$(short "$HERE/../hooks/no-permission-asking" p1)
case "$p" in *ask-async*) ok "short form: names the non-blocking route out" ;;
             *) bad "short form: names the non-blocking route out" "$p" ;; esac

session r2 "Filed #64."
q=$(short "$REFS" r2)
case "$q" in *https://*) ok "short form: shows the replacement, not just the rule" ;;
             *) bad "short form: shows the replacement, not just the rule" "$q" ;; esac

v=$(CLAUDE_HOOK_VERBOSE=1 block "$HOOK" s1)
case "$v" in *"Nothing will resume this turn"*) ok "CLAUDE_HOOK_VERBOSE=1 brings it back" ;;
             *) bad "CLAUDE_HOOK_VERBOSE=1 brings it back" "$v" ;; esac

: > "$TMP/not-a-dir"
u=$(CLAUDE_HOOK_STATE_DIR=$TMP/not-a-dir/sub block "$HOOK" s1)
case "$u" in *"Nothing will resume this turn"*) ok "an unusable state dir stays verbose" ;;
             *) bad "an unusable state dir stays verbose" "$u" ;; esac
case "$u" in *rc=2*) ok "and still blocks" ;; *) bad "and still blocks" "$u" ;; esac

echo "---"
if [ "$fails" -eq 0 ]; then echo "$ran passed"; else echo "$fails of $ran failed"; fi
exit $([ "$fails" -eq 0 ] && echo 0 || echo 1)
