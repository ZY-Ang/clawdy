#!/bin/sh
# interview-window and its deny hook are scoped per session.
#
# sh plugins/pm/tests/interview-window.test.sh

set -u
HERE=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
IW=$HERE/../bin/interview-window
HOOK=$HERE/../hooks/deny-interrupt
TMP=${TMPDIR:-/tmp}/interview-window-test.$$
mkdir -p "$TMP/home"
trap 'rm -rf "$TMP"' EXIT INT TERM

export HOME=$TMP/home
export CLAUDE_INTERVIEW_WINDOW_DIR=$TMP/windows

A=aaaaaaaa-1111-2222-3333-444444444444
B=bbbbbbbb-5555-6666-7777-888888888888

fails=0 ran=0
ok()  { ran=$((ran+1)); printf 'ok   %s\n' "$1"; }
bad() { ran=$((ran+1)); fails=$((fails+1)); printf 'FAIL %s\n' "$1"; [ -n "${2:-}" ] && printf '       %s\n' "$2"
        # Return 0 so that `cond && bad x || ok x` never runs both branches.
        return 0; }

# as <session> <cmd...>: run interview-window as that session.
as() { sid=$1; shift; CLAUDE_CODE_SESSION_ID=$sid sh "$IW" "$@"; }

# ask <session>: the hook's exit code, 0 allow and 2 block.
ask() {
  printf '{"session_id":"%s","hook_event_name":"PreToolUse","tool_name":"AskUserQuestion"}' "$1" \
    | sh "$HOOK" >/dev/null 2>&1
  echo $?
}
allowed() { [ "$(ask "$2")" -eq 0 ] && ok "$1" || bad "$1" "blocked, expected allowed"; }
blocked() { [ "$(ask "$2")" -eq 2 ] && ok "$1" || bad "$1" "allowed, expected blocked"; }

blocked "closed by default: A" "$A"
blocked "closed by default: B" "$B"

as "$A" open >/dev/null 2>&1
allowed "A opens -> A may ask" "$A"
blocked "A opens -> B still may NOT ask" "$B"

as "$B" open >/dev/null 2>&1
allowed "both open -> A may ask" "$A"
allowed "both open -> B may ask" "$B"
as "$A" close >/dev/null 2>&1
blocked "A closes -> A blocked" "$A"
allowed "A closing does NOT revoke B's window" "$B"

as "$B" close >/dev/null 2>&1
as "$A" open >/dev/null 2>&1
# Backdate A's stamp past the window.
find "$CLAUDE_INTERVIEW_WINDOW_DIR/$A" -exec touch -t 202001010000 {} \; 2>/dev/null
blocked "an expired window does not allow" "$A"
[ -f "$CLAUDE_INTERVIEW_WINDOW_DIR/$A" ] && bad "expired window is cleaned up" || ok "expired window is cleaned up"

# Without a session id the owner of a window is unknown, so deny.
as "$A" open >/dev/null 2>&1
printf '{"hook_event_name":"PreToolUse","tool_name":"AskUserQuestion"}' | sh "$HOOK" >/dev/null 2>&1
[ $? -eq 2 ] && ok "no session_id in input -> blocked, not allowed" || bad "no session_id -> blocked"
printf '' | sh "$HOOK" >/dev/null 2>&1
[ $? -eq 2 ] && ok "empty input -> blocked" || bad "empty input -> blocked"
echo 'not json at all' | sh "$HOOK" >/dev/null 2>&1
[ $? -eq 2 ] && ok "unparseable input -> blocked" || bad "unparseable input -> blocked"

out=$(env -u CLAUDE_CODE_SESSION_ID -u CLAUDE_SESSION_ID sh "$IW" open 2>&1); rc=$?
[ "$rc" -eq 2 ] && ok "open without a session id -> exit 2" || bad "open without a session id -> exit 2" "rc=$rc"
case "$out" in *"cannot be scoped"*) ok "and explains why" ;; *) bad "and explains why" "$out" ;; esac

as "$A" close >/dev/null 2>&1
printf '{"session_id":"%s"}' "$A" | CLAUDE_ALLOW_INTERRUPT=1 sh "$HOOK" >/dev/null 2>&1
[ $? -eq 0 ] && ok "CLAUDE_ALLOW_INTERRUPT=1 overrides" || bad "CLAUDE_ALLOW_INTERRUPT=1 overrides"

as "$B" open >/dev/null 2>&1
out=$(as "$A" status 2>&1); rc=$?
[ "$rc" -eq 0 ] && ok "status exits 0 with another session's window open" || bad "status exits 0 with another window open" "rc=$rc"
case "$out" in *"$B"*) ok "status lists another session's open window" ;; *) bad "status lists another session's window" "$out" ;; esac
case "$out" in *"closed"*) ok "and reports this session as closed" ;; *) bad "and reports this session closed" "$out" ;; esac

mkdir -p "$HOME/.claude"; date > "$HOME/.claude/.interview-window"
as "$A" status >/dev/null 2>&1
[ -f "$HOME/.claude/.interview-window" ] && bad "legacy global stamp removed" || ok "legacy global stamp removed"
blocked "and it never allowed anything" "$A"

# Antigravity: camelCase input, and a refusal is JSON with exit 0, because it ignores other exits.
ag() { printf '{"conversationId":"%s","hookEventName":"PreToolUse","toolCall":{"name":"ask_question","args":{}}}' "$1" | sh "$HOOK" 2>/dev/null; }
out=$(ag "$B-ag"); rc=$?
[ "$rc" -eq 0 ] && [ "$(printf '%s' "$out" | jq -r .decision)" = deny ] && ok "Antigravity: denied as JSON with exit 0" \
  || bad "Antigravity: denied as JSON with exit 0" "rc=$rc $out"
cmd=$(printf '%s' "$out" | jq -r .reason | sed -n 's/^first: interview-window //p')
[ "$cmd" = "open --session $B-ag" ] && ok "and names the command that opens this conversation's window" || bad "names the open command" "$cmd"
env -u CLAUDE_CODE_SESSION_ID -u CLAUDE_SESSION_ID sh "$IW" $cmd >/dev/null 2>&1
[ -z "$(ag "$B-ag")" ] && ok "and running it allows the question" || bad "running it allows the question" "$(ag "$B-ag")"
env -u CLAUDE_CODE_SESSION_ID -u CLAUDE_SESSION_ID ANTIGRAVITY_CONVERSATION_ID="$B-ag" sh "$IW" close >/dev/null 2>&1
[ "$(ag "$B-ag" | jq -r .decision)" = deny ] && ok "close uses ANTIGRAVITY_CONVERSATION_ID" || bad "close uses ANTIGRAVITY_CONVERSATION_ID"

echo "---"
if [ "$fails" -eq 0 ]; then echo "$ran passed"; else echo "$fails of $ran failed"; fi
exit $([ "$fails" -eq 0 ] && echo 0 || echo 1)
