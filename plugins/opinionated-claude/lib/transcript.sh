# tail_turn <transcript>: print enough of the JSONL tail to hold the last human message and assistant entry.
# Reading the whole file of a long session can exceed the Stop-hook timeout.
tail_turn() {
  _size=$(wc -c < "$1" | tr -d ' ') _n=262144
  while [ "$_n" -lt "$_size" ]; do
    # The window starts mid-line, so drop the partial line.
    _win=$(tail -c "$_n" "$1" | sed 1d)
    # A human message is a user entry with no tool_result.
    if printf '%s\n' "$_win" | jq -se '
         any(.[]; .type == "assistant")
         and any(.[]; .type == "user"
                 and ( (.message.content | type) == "string"
                       or ( [ .message.content[]?.type ] | index("tool_result") | not ) ))
       ' >/dev/null 2>&1; then
      printf '%s\n' "$_win"
      return
    fi
    _n=$((_n * 4))
  done
  cat "$1"
}
