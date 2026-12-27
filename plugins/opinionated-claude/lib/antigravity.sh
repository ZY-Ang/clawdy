# Lets a Claude Code Stop hook run in Antigravity. Source it after setting INPUT.
# For Antigravity input it re-runs the hook ($0) on a transcript in Claude Code's shape, then prints
# the JSON decision Antigravity expects and exits. For any other input it does nothing.
# Input contract: https://antigravity.google/docs/hooks/
# Google does not document the transcript, so its field names come from files other projects published.

# ag_turn <transcript>: the records from the last user message on, in Claude Code's shape.
ag_turn() {
  _size=$(wc -c < "$1" | tr -d ' ') _n=262144
  # The whole file of a long session can take longer than the hook timeout.
  while [ "$_n" -lt "$_size" ]; do
    tail -c "$_n" "$1" | sed 1d | grep -q '"type":[[:space:]]*"USER_INPUT"' && break
    _n=$((_n * 4))
  done
  if [ "$_n" -lt "$_size" ]; then tail -c "$_n" "$1" | sed 1d; else cat "$1"; fi \
    | jq -Rc 'fromjson? // empty' \
    | jq -sc --argjson idle "$AG_IDLE" '
        ( [ range(0; length) as $i | select(.[$i].type == "USER_INPUT") | $i ] | last // 0 ) as $start
        | .[$start:][]
        | if .type == "USER_INPUT" then { type: "user", message: { content: (.content // "") } }
          elif .type == "PLANNER_RESPONSE" then
            { type: "assistant", message: { content: (
                [ select((.content // "") != "") | { type: "text", text: .content } ]
                + [ .tool_calls[]?
                    | if .name == "run_command"
                      then { type: "tool_use", name: "Bash", input: { run_in_background: ($idle | not) } }
                      else { type: "tool_use", input: (.args // {}),
                             name: ({ schedule: "ScheduleWakeup", invoke_subagent: "Agent" }[.name] // .name) }
                      end ] ) } }
          else empty end'
}

# True when the turn ends in a reply. The reply can be written shortly after the hook starts.
ag_replied() {
  jq -se 'last | .type == "assistant" and ([ .message.content[].type ] == ["text"])' "$1" >/dev/null 2>&1
}

ag_allow() { printf '{}\n'; exit 0; }

case "$INPUT" in
  *'"transcriptPath"'*)
    command -v jq >/dev/null 2>&1 || ag_allow
    # Only a turn that ended by itself, and was not already sent back once, is checked.
    printf '%s' "$INPUT" | jq -e '
      .continuationActive != true and (.terminationReason // "NO_TOOL_CALL") == "NO_TOOL_CALL"
    ' >/dev/null 2>&1 || ag_allow
    AG_IDLE=$(printf '%s' "$INPUT" | jq '.fullyIdle != false')
    AG_FILE=$(printf '%s' "$INPUT" | jq -r '.transcriptPath // ""')
    case "$AG_FILE" in '~/'*) AG_FILE=$HOME/${AG_FILE#'~/'} ;; esac
    AG_KEY=$AG_FILE
    # transcript.jsonl cuts long replies short, and these hooks read the end of the reply.
    [ -f "${AG_FILE%.jsonl}_full.jsonl" ] && AG_FILE=${AG_FILE%.jsonl}_full.jsonl
    [ -f "$AG_FILE" ] || ag_allow

    AG_TMP=$(mktemp) || ag_allow
    trap 'rm -f "$AG_TMP" || :' EXIT
    for _try in 1 2 3; do
      ag_turn "$AG_FILE" > "$AG_TMP" 2>/dev/null
      ag_replied "$AG_TMP" && break
      [ "$_try" = 3 ] && ag_allow
      sleep 1
    done

    AG_REASON=$(jq -nc --arg t "$AG_TMP" '{ transcript_path: $t }' \
      | HOOK_SESSION_KEY=$AG_KEY sh "$0" 2>&1 >/dev/null)
    [ $? -eq 2 ] || ag_allow
    jq -nc --arg r "$AG_REASON" '{ decision: "continue", reason: $r }'
    exit 0 ;;
esac
