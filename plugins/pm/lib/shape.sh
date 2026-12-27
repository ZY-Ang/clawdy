# Length and blocker checks for issue bodies and questions.
# The prose rule mirrors devloop's pr-desc-check; change both together.
# CLAUDE_ISSUE_PROSE_MAX and CLAUDE_ISSUE_CHAR_MAX override the limits.

PROSE_MAX=${CLAUDE_ISSUE_PROSE_MAX:-12}
CHAR_MAX=${CLAUDE_ISSUE_CHAR_MAX:-4000}

# prose_lines <file> -> "<lines> <chars>"
prose_lines() {
  awk '
    BEGIN { in_details = 0; in_code = 0; lines = 0; chars = 0 }
    {
      line = $0
      lower = tolower(line)
      if (index(lower, "<details")) { in_details = 1 }
      if (in_details) { if (index(lower, "</details>")) in_details = 0; next }
      if (line ~ /^[[:space:]]*```/) { in_code = !in_code; next }
      if (in_code) next
      if (line ~ /^[[:space:]]*$/) next
      if (line ~ /^[[:space:]]*[-*+][[:space:]]/) next      # bullets
      if (line ~ /^[[:space:]]*[0-9]+[.)][[:space:]]/) next # numbered
      if (line ~ /^[[:space:]]*#/) next                     # headings
      if (line ~ /^[[:space:]]*>/) next                     # quotes
      if (line ~ /^[[:space:]]*\|/) next                    # tables
      if (line ~ /^[[:space:]]*</) next                     # raw html
      lines++; chars += length(line)
    }
    END { print lines, chars }
  ' "$1"
}

# check_shape <body-file> <label-for-errors> -> 0 ok, 1 too long (message on stderr)
check_shape() {
  set -- $(prose_lines "$1") "$2"
  _l=$1 _c=$2 _what=$3
  if [ "$_l" -le "$PROSE_MAX" ] && [ "$_c" -le "$CHAR_MAX" ]; then return 0; fi
  {
    printf '%s is a wall of text: %s prose lines, %s chars (max %s / %s).\n\n' \
      "$_what" "$_l" "$_c" "$PROSE_MAX" "$CHAR_MAX"
    printf 'Nobody reads these quickly, which is the point of filing one. Lead with what\n'
    printf 'you need, then collapse the reasoning:\n\n'
    printf '  <details><summary>How I got here</summary>\n\n  ...the arithmetic...\n\n  </details>\n\n'
    printf 'Bullets, headings, tables and code blocks are free. Only paragraphs count.\n'
  } >&2
  return 1
}

# check_blocker <access|decision|fact> [reason] -> 0 to file, 1 refused.
# A question must name what blocks it, so that decisions are not just passed to a human.
check_blocker() {
  case "$1" in
    access)
      return 0 ;;   # no credential, no permission, no network. Genuinely stuck.
    decision)
      [ -n "${2:-}" ] && return 0
      {
        printf 'A "decision" question needs --irreversible "<why acting first cannot be undone>".\n\n'
        printf 'If you can act and undo it, that is not a decision to escalate -- it is a\n'
        printf 'choice you are allowed to make. State your assumption, act on it, and say\n'
        printf 'which reading you took.\n'
      } >&2
      return 1 ;;
    fact)
      {
        printf 'A fact you cannot obtain is not a question for a human.\n\n'
        printf 'Act on the safest reading, say plainly which one you took, and file a TASK\n'
        printf 'to confirm it later:\n\n'
        printf '  file-issue task "Confirm <the fact>" --body "Assumed <X> in <where>. If <Y>, revisit."\n\n'
        printf 'Filing it as a question stops the work and hands a decision to someone who\n'
        printf 'has to go and look it up themselves.\n'
      } >&2
      return 1 ;;
    *)
      printf 'questions: --blocked-on must be one of: access, decision, fact\n' >&2
      return 1 ;;
  esac
}
