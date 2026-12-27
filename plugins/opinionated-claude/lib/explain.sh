# Print a hook's full rationale the first time it blocks in a session, and a short form after.
# Env: CLAUDE_HOOK_VERBOSE=1 always prints the long form; CLAUDE_HOOK_STATE_DIR holds the state.
# Callers set TRANSCRIPT first, which identifies the session unless HOOK_SESSION_KEY does.

# explain <hook> <what happened> <the fix> <escapes>, long form on stdin.
# The fix must stand alone, because after the first block or a compaction it may be all the model sees.
explain() {
  _hook=$1 _what=$2 _fix=$3 _esc=$4
  printf 'Blocked by %s: %s\n%s\n' "$_hook" "$_what" "$_fix" >&2
  if _explain_first "$_hook"; then
    printf '\n' >&2
    cat >&2
  else
    cat >/dev/null
    printf 'Escapes: %s. Full rationale: CLAUDE_HOOK_VERBOSE=1.\n' "$_esc" >&2
  fi
}

# Returns 0 the first time, 1 after; errors return 0 so the rationale is never lost.
_explain_first() {
  case "${CLAUDE_HOOK_VERBOSE:-}" in 1|true) return 0 ;; esac
  _dir=${CLAUDE_HOOK_STATE_DIR:-${TMPDIR:-/tmp}/opinionated-claude}
  mkdir -p "$_dir" 2>/dev/null || return 0
  # Hashed because the transcript path is not a filename and its basename is not unique.
  _key=$(printf '%s' "${HOOK_SESSION_KEY:-${TRANSCRIPT:-}}" | cksum | cut -d' ' -f1)
  _f=$_dir/$1.$_key
  [ -e "$_f" ] && return 1
  : > "$_f" 2>/dev/null || return 0
  return 0
}
