#!/bin/sh
# The four Stop hooks, given Antigravity's input and conversation file.
#
# sh plugins/opinionated-claude/tests/antigravity.test.sh
# The records follow samples published by other projects, because Google documents no format:
#   https://github.com/akitaonrails/ai-memory/issues/2581
#   https://github.com/danyo1399/opengit/issues/133

set -u
HERE=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
HOOKS=$HERE/../hooks
TMP=${TMPDIR:-/tmp}/antigravity-test.$$
mkdir -p "$TMP/logs"
trap 'rm -rf "$TMP" || :' EXIT INT TERM
export CLAUDE_HOOK_STATE_DIR=$TMP/state HOME=$TMP
unset CLAUDE_ALLOW_ASKING CLAUDE_REFERENCE_LINKS CLAUDE_HOOK_VERBOSE 2>/dev/null || :
T=$TMP/logs/transcript.jsonl

fails=0 ran=0
ok()  { ran=$((ran+1)); printf 'ok   %s\n' "$1"; }
bad() { ran=$((ran+1)); fails=$((fails+1)); printf 'FAIL %s\n' "$1"; [ -n "${2:-}" ] && printf '       %s\n' "$2"
        return 0; }

user()  { jq -nc --arg c "<USER_REQUEST>$1</USER_REQUEST>" '{step_index:0,source:"USER_EXPLICIT",type:"USER_INPUT",status:"DONE",content:$c}'; }
reply() { jq -nc --arg c "$1" '{step_index:9,source:"MODEL",type:"PLANNER_RESPONSE",status:"DONE",content:$c}'; }
call()  { jq -nc --arg n "$1" '{step_index:2,source:"MODEL",type:"PLANNER_RESPONSE",status:"DONE",thinking:"x",tool_calls:[{name:$n,args:{}}]}
                               ,{step_index:3,source:"MODEL",type:"GENERIC",status:"DONE",content:"Command exited with code 0."}'; }

# stop <hook> [jq filter on the input]: what the hook prints; $rc is its exit code.
stop() {
  jq -nc --arg t "$T" '{executionNum:0,terminationReason:"NO_TOOL_CALL",fullyIdle:true,continuationActive:false,
                        hookEventName:"Stop",conversationId:"c1",transcriptPath:$t}' | jq -c "${2:-.}" \
    | sh "$HOOKS/$1" 2>/dev/null
}
sent_back() { [ "$(printf '%s' "$2" | jq -r .decision 2>/dev/null)" = continue ] && ok "$1" || bad "$1" "$2"; }
allowed()   { [ "$2" = '{}' ] && ok "$1" || bad "$1" "$2"; }

{ user "fix it"; call run_command; reply "Fixed. Want me to open a PR?"; } > "$T"
out=$(stop no-permission-asking); rc=$?
sent_back "asking permission is sent back" "$out"
[ "$rc" -eq 0 ] && ok "with exit 0, since Antigravity ignores a decision with any other" || bad "exit 0" "rc=$rc"
case "$(printf '%s' "$out" | jq -r .reason)" in *"want me to"*) ok "and the reason names the phrase" ;; *) bad "reason names the phrase" "$out" ;; esac
allowed "a continued turn is not sent back again" "$(stop no-permission-asking '.continuationActive = true')"
allowed "a turn the user cancelled is left alone" "$(stop no-permission-asking '.terminationReason = "USER_CANCELED"')"

long=$(stop no-permission-asking | jq -r '.reason | length'); first=$(printf '%s' "$out" | jq -r '.reason | length')
[ "$long" -lt "$first" ] && ok "the second refusal in a conversation is the short one" || bad "second refusal is short" "$first then $long"

{ user "fix it"; reply "Fixed the parser."; } > "$T"
allowed "a plain report is allowed" "$(stop no-permission-asking)"

{ user "is it live?"; reply "It is deployed."; } > "$T"
sent_back "a claim with no tool call is sent back" "$(stop no-unevidenced-claims)"
{ user "is it live?"; call run_command; reply "It is deployed."; } > "$T"
allowed "a claim after a tool call is allowed" "$(stop no-unevidenced-claims)"
{ user "a"; call run_command; reply "ok"; user "is it live?"; reply "It is deployed."; } > "$T"
sent_back "a tool call in an earlier turn does not count" "$(stop no-unevidenced-claims)"

{ user "go"; call run_command; reply "I'll file the issue next."; } > "$T"
sent_back "announced work is sent back" "$(stop no-announced-work)"
allowed "unless a background command is still running" "$(stop no-announced-work '.fullyIdle = false')"
{ user "go"; call schedule; reply "I'll check again in an hour."; } > "$T"
allowed "or a timer was set" "$(stop no-announced-work)"

{ user "status?"; reply "Merged #64."; } > "$T"
sent_back "a bare reference is sent back" "$(stop no-bare-refs)"

# transcript.jsonl cuts long replies short, so the full file wins when it exists.
{ user "status?"; reply "Long report, cut"; } > "$T"
{ user "status?"; reply "Long report. Want me to go on?"; } > "$TMP/logs/transcript_full.jsonl"
sent_back "the uncut file is read when there is one" "$(stop no-permission-asking)"
rm -f "$TMP/logs/transcript_full.jsonl"

{ user "status?"; call run_command; } > "$T"
allowed "a reply that is not written yet is not guessed at" "$(stop no-permission-asking)"
{ user "status?"; echo '{"torn'; reply "Want me to go on?"; } > "$T"
sent_back "a broken line is skipped" "$(stop no-permission-asking)"
( sleep 1; reply "Want me to go on?" >> "$T" ) & { user "status?"; } > "$T"
sent_back "a reply written a moment late is still read" "$(stop no-permission-asking)"
wait
allowed "a missing file is allowed" "$(stop no-permission-asking '.transcriptPath = "/nonexistent"')"
{ user "status?"; reply "Want me to go on?"; } > "$T"
sent_back "a path that starts with ~ is found" "$(stop no-permission-asking '.transcriptPath = "~/logs/transcript.jsonl"')"

# Longer than the first window that is read from the end of the file.
{ user "go"; i=0; while [ $i -lt 40 ]; do jq -nc --arg p "$(printf '%09000d' 0)" '{type:"GENERIC",source:"MODEL",status:"DONE",content:$p}'; i=$((i+1)); done
  call run_command; reply "It is deployed."; } > "$T"
allowed "a turn longer than the first window keeps its tool calls" "$(stop no-unevidenced-claims)"

echo "---"
if [ "$fails" -eq 0 ]; then echo "$ran passed"; else echo "$fails of $ran failed"; fi
exit $([ "$fails" -eq 0 ] && echo 0 || echo 1)
