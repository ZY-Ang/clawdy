# Writes a question to disk before filing it, so a failed send or dead session cannot lose it.
# Notes live in $CLAUDE_QUESTIONS_DIR/<session id>/.

QUESTIONS_DIR=${CLAUDE_QUESTIONS_DIR:-$HOME/.claude/questions}

# A display name is not in the environment, so directories use the session id.
q_session() { printf '%s' "${CLAUDE_CODE_SESSION_ID:-${CLAUDE_SESSION_ID:-${ANTIGRAVITY_CONVERSATION_ID:-unsessioned}}}"; }
q_dir()     { printf '%s/%s' "$QUESTIONS_DIR" "$(q_session)"; }

# `\+` is GNU-only; BSD sed reads it as a literal plus.
slugify() {
  printf '%s' "$1" \
    | tr '[:upper:]' '[:lower:]' \
    | sed -e 's/[^a-z0-9][^a-z0-9]*/-/g' -e 's/^-//' -e 's/-$//' \
    | cut -c1-48
}

# A short typeable id, unique among a backlog of notes but not cryptographic.
q_newid() {
  _r=$(head -c8 /dev/urandom 2>/dev/null | od -An -tu1 2>/dev/null | tr -dc '0-9')
  # No urandom or od: fall back to the clock and PID.
  [ -n "$_r" ] || _r=$(printf '%s%s' "$(date +%s)" "$$" | tr -dc '0-9')
  _c=$(printf '%s' "$_r" | cksum | cut -d' ' -f1)
  printf 'q-%05d' "$(( _c % 100000 ))"
}

# persist_question <kind> <title> <body> -> prints the path it wrote
persist_question() {
  _kind=$1 _title=$2 _body=$3
  # `questions sync` sets this so re-filing a note does not copy it.
  [ "${CLAUDE_QUESTIONS_NO_PERSIST:-}" = "1" ] && return 1

  _d=$(q_dir)
  mkdir -p "$_d" 2>/dev/null || { echo "persist: cannot create $_d" >&2; return 1; }

  # Warn but still write, since refusing would lose the question.
  [ "$(q_session)" = "unsessioned" ] && \
    echo "persist: no session id, so this note is unscoped and shared with every other unsessioned agent" >&2

  _id=$(q_newid)
  _f="$_d/$(date -u +%Y-%m-%d)-$(slugify "$_title")-$_id.md"
  {
    printf '# %s\n\n' "$_title"
    printf -- '- id: %s\n' "$_id"
    printf -- '- kind: %s\n' "$_kind"
    printf -- '- status: open\n'
    printf -- '- asked: %s\n' "$(date -u +'%Y-%m-%dT%H:%M:%SZ')"
    printf -- '- topic: %s\n' "$(slugify "$_title")"
    printf -- '- cwd: %s\n' "$PWD"
    printf -- '- session: %s\n' "$(q_session)"
    # Recorded so `questions sync` re-files under the same agent.
    # command -v because not every caller sources agent-scope, and set -e would exit.
    _agent=""
    command -v agent_name >/dev/null 2>&1 && _agent=$(agent_name)
    [ -n "$_agent" ] && printf -- '- agent: %s\n' "$_agent"
    _remote=$(git remote get-url origin 2>/dev/null || true)
    [ -n "$_remote" ] && printf -- '- repo: %s\n' "$_remote"
    printf -- '- filed: no\n'
    printf '\n---\n\n%s\n' "$_body"
  } > "$_f" 2>/dev/null || { echo "persist: cannot write $_f" >&2; return 1; }

  printf '%s' "$_f"
}

# set_field <path> <key> <value> -- rewrite one metadata line in place.
# awk plus mv, because sed -i differs between GNU and BSD and must not leave a partial note.
set_field() {
  [ -f "$1" ] || return 1
  _t="$1.tmp.$$"
  # awk exits 3 for an absent key, which set -e must not treat as fatal.
  _rc=0
  awk -v k="- $2: " -v v="$3" '
    index($0, k) == 1 { print k v; found = 1; next }
    { print }
    END { if (!found) exit 3 }
  ' "$1" > "$_t" 2>/dev/null || _rc=$?
  case $_rc in
    0) mv "$_t" "$1" 2>/dev/null ;;
    # Insert an absent key before `---`; after it, it would become part of the question body.
    3) awk -v line="- $2: $3" '
         !done && /^---$/ { print line; print ""; done = 1 }
         { print }
         END { if (!done) print line }
       ' "$_t" > "$_t.2" 2>/dev/null && mv "$_t.2" "$1" 2>/dev/null && rm -f "$_t" ;;
    *) rm -f "$_t" 2>/dev/null; return 1 ;;
  esac
}

get_field() { sed -n "s/^- $2: //p" "$1" 2>/dev/null | head -1; }

mark_filed() { set_field "$1" filed "$2"; }
