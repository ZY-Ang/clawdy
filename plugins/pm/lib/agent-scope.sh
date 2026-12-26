# Which agent an item belongs to, when several share one tracker.
# PM_AGENT=<name> gives the label agent-<name>; PM_AGENT=auto uses the session name from
# $CLAUDE_SESSIONS_DIR/$CLAUDE_PID.json. --agent beats PM_AGENT; unset means no scoping.

# _agent_slug <text> -> a label-safe form, or nothing.
# Session names are free text.
_agent_slug() {
  printf '%s' "${1:-}" | tr '[:upper:]' '[:lower:]' \
    | sed -e 's/[^a-z0-9._-]\{1,\}/-/g' -e 's/^-*//' -e 's/-*$//'
}

# _agent_session_record -> path to this session's harness record, if it exists.
_agent_session_record() {
  [ -n "${CLAUDE_PID:-}" ] || return 1
  _r="${CLAUDE_SESSIONS_DIR:-$HOME/.claude/sessions}/$CLAUDE_PID.json"
  [ -f "$_r" ] || return 1
  printf '%s' "$_r"
}

# _agent_derived -> the session's current name, slugified, or nothing.
_agent_derived() {
  _r=$(_agent_session_record) || return 1
  command -v jq >/dev/null 2>&1 || return 1
  _agent_slug "$(jq -r '.name // empty' "$_r" 2>/dev/null)"
}

# _agent_former -> names this session used to have, slugified, one per line.
# Without them a rename orphans what the session already filed.
_agent_former() {
  _r=$(_agent_session_record) || return 0
  command -v jq >/dev/null 2>&1 || return 0
  jq -r '.formerNames[]?.name // empty' "$_r" 2>/dev/null | while IFS= read -r _n; do
    _s=$(_agent_slug "$_n"); [ -n "$_s" ] && printf '%s\n' "$_s"
  done
}

# agent_name -> the configured name, or nothing.
# AGENT_OVERRIDE is what a caller sets from its own --agent flag.
agent_name() {
  _v=${AGENT_OVERRIDE:-${PM_AGENT:-}}
  [ "$_v" = auto ] || { printf '%s' "$_v"; return 0; }
  _agent_derived || true
}

# agent_auto_unresolved -> 0 when `auto` was asked for and produced nothing.
# Callers warn so this does not silently behave like unset.
agent_auto_unresolved() {
  [ "${AGENT_OVERRIDE:-${PM_AGENT:-}}" = auto ] || return 1
  [ -z "$(agent_name)" ]
}

# agent_label -> agent-<name>, or nothing when unset.
agent_label() {
  _n=$(agent_name)
  [ -n "$_n" ] || return 0
  printf 'agent-%s' "$_n"
}

# agent_name_ok <name> -> 0 if it can be half of a label.
# A space would get the label rejected or split.
agent_name_ok() {
  case "${1:-}" in
    '') return 1 ;;
    *[!A-Za-z0-9._-]*) return 1 ;;
    *) return 0 ;;
  esac
}

# agent_owner <label>... -> the name in the first agent-* label, or nothing.
agent_owner() {
  for _l in "$@"; do
    case "$_l" in agent-*) printf '%s' "${_l#agent-}"; return 0 ;; esac
  done
  return 0
}

# agent_may_claim <label>... -> 0 if the current agent may take this item.
# Only a label naming a different agent refuses, so unlabelled issues stay claimable.
agent_may_claim() {
  _owner=$(agent_owner "$@")
  [ -n "$_owner" ] || return 0
  _me=$(agent_name)
  [ -n "$_me" ] || return 0
  [ "$_owner" = "$_me" ] && return 0
  # A former name is still this session.
  _agent_former | grep -qx -- "$_owner"
}
