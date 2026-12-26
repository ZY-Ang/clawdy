#!/bin/sh
# A state word describes something observed. A turn with no tool call knew
# nothing, so its "verified" is a guess wearing a report's clothes.
#
#   sh plugins/opinionated-claude/tests/claims.test.sh

set -u
HERE=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
HOOK=$HERE/../hooks/no-unevidenced-claims
TMP=${TMPDIR:-/tmp}/claims-test.$$
mkdir -p "$TMP"
trap 'rm -rf "$TMP"' EXIT INT TERM
CLAUDE_HOOK_STATE_DIR=$TMP/explained; export CLAUDE_HOOK_STATE_DIR
command -v jq >/dev/null 2>&1 || { echo "claims.test: jq required" >&2; exit 1; }

fails=0 ran=0
ok()  { ran=$((ran+1)); printf 'ok   %s\n' "$1"; }
bad() { ran=$((ran+1)); fails=$((fails+1)); printf 'FAIL %s\n' "$1"; [ -n "${2:-}" ] && printf '       %s\n' "$2"
        return 0; }

# turn <tools: 0|1> <final-text>  ->  exit code
turn() {
  { printf '{"type":"user","message":{"content":"go"}}\n'
    [ "$1" = 1 ] && printf '{"type":"assistant","message":{"content":[{"type":"tool_use","name":"Bash","input":{"command":"true"}}]}}\n'
    printf '%s' "$2" | jq -Rc '{type:"assistant",message:{content:[{type:"text",text:.}]}}'
  } > "$TMP/t.jsonl"
  printf '{"transcript_path":"%s","stop_hook_active":false}' "$TMP/t.jsonl" | sh "$HOOK" >/dev/null 2>&1
  echo $?
}
blocks() { if [ "$(turn "$2" "$3")" -eq 2 ]; then ok "$1"; else bad "$1" "not blocked"; fi; }
allows() { if [ "$(turn "$2" "$3")" -eq 0 ]; then ok "$1"; else bad "$1" "blocked, should not be"; fi; }

# --- the failure: the word with nothing read --------------------------------
blocks "verified, no tools"  0 "The deployment is verified: routing is healthy and the certificates are fine."
blocks "deployed, no tools"  0 "Deployed to the cluster; traffic is on the new image."
blocks "is done, no tools"   0 "The migration is done."
blocks "recreated, no tools" 0 "The container was recreated with the new pin."

# --- the same words with a tool call are the point of the vocabulary --------
allows "verified, one tool"  1 "Verified: /version reports v0.1.13 and healthz is green."
allows "deployed, one tool"  1 "Deployed; /version confirms the commit."

# --- reports that carry no state word are never this hook's business --------
allows "no claim, no tools"  0 "Two nodes closed; the queue holds three decisions."
allows "correcting-family report, no tools" 0 "Corrected the comment; the rule now reads right."

echo "---"
[ "$fails" -eq 0 ] && echo "$ran passed" || { echo "$fails of $ran failed"; exit 1; }
