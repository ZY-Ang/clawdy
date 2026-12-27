# Marks agent-written text so "has a human replied?" can be checked mechanically.
# Agents post with the human's token on GitHub, so the author cannot tell them apart.
# A missing mark is added rather than rejected.
# The blank line after the mark stops markdown joining it to the first paragraph.

AGENT_MARK='🤖'

# agent_prefix <body> -> the body, marked, on stdout. Idempotent.
agent_prefix() {
  case "$1" in
    "$AGENT_MARK"*) printf '%s' "$1" ;;
    *) printf '%s\n\n%s' "$AGENT_MARK" "$1" ;;
  esac
}

# agent_authored <body> -> 0 if this text was posted by an agent.
agent_authored() {
  case "$1" in "$AGENT_MARK"*) return 0 ;; *) return 1 ;; esac
}
