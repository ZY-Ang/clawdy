# The GitLab provider, through the glab CLI.
# The host is left to glab's config or GITLAB_HOST, so requests are never silently redirected.

PROVIDER_ERR=""

# _glab_read <args...> -- run glab, stdout passes through, stderr into PROVIDER_ERR.
_glab_read() {
  _pe=${TMPDIR:-/tmp}/pm-provider.$$.err
  glab "$@" 2>"$_pe"
  _prc=$?
  PROVIDER_ERR=$(cat "$_pe" 2>/dev/null || :)
  rm -f "$_pe" 2>/dev/null || :
  return $_prc
}

# _glab_write <args...> -- run glab, discard stdout, keep stderr in PROVIDER_ERR.
_glab_write() {
  PROVIDER_ERR=$(glab "$@" 2>&1 >/dev/null)
}

# _glab_project [<repo>] -- sets PM_PROJ to the project path with / encoded as %2F.
# With no repo it asks glab, so the answer matches glab's configured host.
# Sets a variable because $( ) is a subshell and would drop PROVIDER_ERR.
_glab_project() {
  _r=${1:-}
  if [ -z "$_r" ]; then
    _r=$(glab repo view -F json 2>/dev/null \
         | jq -r '.path_with_namespace // .full_name // empty' 2>/dev/null)
  fi
  [ -n "$_r" ] || {
    PROVIDER_ERR="no project given, and none could be inferred from the working directory"
    return 1; }
  PM_PROJ=$(printf '%s' "$_r" | sed 's|/|%2F|g')
}

provider_name() { printf 'gitlab'; }

# The glyph that references a code-review item on this backend.
# An MR is !n; #n would read as an issue.
provider_pr_ref_mark() { printf '!'; }

provider_available() { command -v glab >/dev/null 2>&1; }

# provider_issues <repo> -> open issues, normalised, as a JSON array.
# comments and blockedBy are empty: each would cost a call per issue.
provider_issues() {
  _repo=${1:-}
  # glab does not auto-paginate, so fetch pages until PM_LIMIT or a short page.
  _limit=${PM_LIMIT:-500}
  _page=1
  _all=${TMPDIR:-/tmp}/pm-gitlab.$$.all
  _tmp=${TMPDIR:-/tmp}/pm-gitlab.$$.json
  jq -n '[]' > "$_all"
  while :; do
    _glab_read issue list ${_repo:+-R "$_repo"} --output json --page "$_page" --per-page 100 > "$_tmp"
    _rc=$?
    [ "$_rc" -eq 0 ] || { rm -f "$_tmp" "$_all" 2>/dev/null; return "$_rc"; }
    jq -s '.[0] + .[1]' "$_all" "$_tmp" > "$_all.next" && mv "$_all.next" "$_all"
    _this=$(jq 'length' "$_tmp")
    _got=$(jq 'length' "$_all")
    [ "$_this" -lt 100 ] && break
    [ "$_got" -ge "$_limit" ] && break
    _page=$((_page + 1))
  done
  jq -r --argjson limit "$_limit" '
    [ limit($limit; .[]) | { number: .iid,
              title,
              state: (if .state == "opened" then "OPEN"
                      elif .state == "closed" then "CLOSED"
                      else (.state // "" | ascii_upcase) end),
              labels: (.labels // []),
              createdAt: .created_at,
              updatedAt: .updated_at,
              comments: [],
              blockedBy: [] } ]' < "$_all"
  _rc=$?
  rm -f "$_tmp" "$_all" 2>/dev/null
  return "$_rc"
}

# provider_issue <n> <repo> -> one issue, normalised, as JSON.
provider_issue() {
  _n=${1:?}; _repo=${2:-}
  _tmp=${TMPDIR:-/tmp}/pm-gitlab.$$.json
  _glab_read issue view "$_n" ${_repo:+-R "$_repo"} --output json > "$_tmp"
  _rc=$?
  [ "$_rc" -eq 0 ] || { rm -f "$_tmp" 2>/dev/null; return "$_rc"; }
  jq -r '
    { number: .iid,
      title,
      state: (if .state == "opened" then "OPEN"
              elif .state == "closed" then "CLOSED"
              else (.state // "" | ascii_upcase) end),
      labels: (.labels // []),
      body: (.description // "") }' < "$_tmp"
  _rc=$?
  rm -f "$_tmp" 2>/dev/null
  return "$_rc"
}

# The write half. glab takes bodies as arguments, not stdin.

# provider_comment <n> <body> <repo> -- post a comment (already marked by the caller)
provider_comment() {
  _n=${1:?}; _body=${2:?}; _repo=${3:-}
  # shellcheck disable=SC2086
  _glab_write issue note "$_n" -m "$_body" ${_repo:+-R "$_repo"}
}

# $3 is add|remove.
provider_label() {
  _n=${1:?}; _label=${2:?}; _op=${3:?}; _repo=${4:-}
  case "$_op" in
    add)    # shellcheck disable=SC2086
            _glab_write issue update "$_n" -l "$_label" ${_repo:+-R "$_repo"} ;;
    remove) # shellcheck disable=SC2086
            _glab_write issue update "$_n" -u "$_label" ${_repo:+-R "$_repo"} ;;
    *) return 2 ;;
  esac
}

provider_close_issue() {
  _n=${1:?}; _reason=${2:-}; _repo=${3:-}
  # GitLab has no close reasons, so the reason argument is never applied.
  PROVIDER_CLOSE_REASON_APPLIED=0
  # shellcheck disable=SC2086
  _glab_write issue close "$_n" ${_repo:+-R "$_repo"}
}

# Best-effort: an existing label is not an error.
provider_ensure_label() {
  _label=${1:?}; _repo=${2:-}
  # shellcheck disable=SC2086
  glab label create -n "$_label" ${_repo:+-R "$_repo"} >/dev/null 2>&1 || true
  return 0
}

# provider_create_issue <repo> <title> [label ...] -> URL on stdout; body on stdin.
# -y skips the prompt that would hang a non-interactive run.
# On a TTY glab prints a title line above the URL.
provider_create_issue() {
  _repo=${1:-}; _title=${2:?}; shift 2
  _body=$(cat)
  # Rebuild "$@" from the labels as --label pairs.
  set -- $(for _l in "$@"; do printf -- '--label\n%s\n' "$_l"; done)
  # shellcheck disable=SC2086
  _glab_read issue create -t "$_title" -d "$_body" -y "$@" ${_repo:+-R "$_repo"}
}

provider_issue_labels() {
  _n=${1:?}; _repo=${2:-}
  _tmp=${TMPDIR:-/tmp}/pm-gitlab.$$.json
  _glab_read issue view "$_n" ${_repo:+-R "$_repo"} --output json > "$_tmp"
  _rc=$?
  [ "$_rc" -eq 0 ] || { rm -f "$_tmp" 2>/dev/null; return "$_rc"; }
  jq -r '.labels[]?' < "$_tmp"
  _rc=$?
  rm -f "$_tmp" 2>/dev/null
  return "$_rc"
}

# provider_open_draft_pr <branch> <title> <body> <base> <repo> -> URL on stdout
provider_open_draft_pr() {
  _branch=${1:?}; _title=${2:?}; _body=${3:?}; _base=${4:?}; _repo=${5:-}
  # shellcheck disable=SC2086
  _glab_read mr create -s "$_branch" -b "$_base" -t "$_title" -d "$_body" \
     --draft -y ${_repo:+-R "$_repo"}
}

# Empty output means no open MR; non-zero means glab could not be asked.
provider_find_pr() {
  _branch=${1:?}; _repo=${2:-}
  _tmp=${TMPDIR:-/tmp}/pm-gitlab.$$.json
  _glab_read mr list -s "$_branch" -F json ${_repo:+-R "$_repo"} --per-page 100 > "$_tmp"
  _rc=$?
  [ "$_rc" -eq 0 ] || { rm -f "$_tmp" 2>/dev/null; return "$_rc"; }
  jq -r '.[0].iid // empty' < "$_tmp" 2>/dev/null
  _rc=$?
  rm -f "$_tmp" 2>/dev/null
  return "$_rc"
}

# provider_pr_activity <branch> [repo] -> "<draft>\t<updatedAt>" for the open MR, or nothing.
# Older GitLab says work_in_progress where newer says draft.
provider_pr_activity() {
  _branch=${1:?}; _repo=${2:-}
  _tmp=${TMPDIR:-/tmp}/pm-gitlab.$$.json
  _glab_read mr list -s "$_branch" -F json ${_repo:+-R "$_repo"} --per-page 100 > "$_tmp"
  _rc=$?
  [ "$_rc" -eq 0 ] || { rm -f "$_tmp" 2>/dev/null; return "$_rc"; }
  jq -r '.[0] // empty | "\(.draft // .work_in_progress // false)\t\(.updated_at)"' < "$_tmp" 2>/dev/null
  _rc=$?
  rm -f "$_tmp" 2>/dev/null
  return "$_rc"
}

# provider_needs_human <repo> -> open issues awaiting a person, as JSON; 2 if it could not ask.
# Notes need a token and one call per issue.
# System notes are dropped, or one after an agent reply would read as a human answer.
provider_needs_human() {
  _repo=${1:-}
  _glab_project "$_repo" || return 2
  _tmp=$(mktemp)
  # The server clamps per_page to 100, so page.
  _limit=${PM_LIMIT:-100}
  # A non-number makes `[ -ge ]` error and the loop never stop; 0 would empty the result.
  case "$_limit" in
    ''|*[!0-9]*|0)
      PROVIDER_ERR="PM_LIMIT must be a positive whole number, got: $_limit"
      rm -f "$_tmp" 2>/dev/null; return 2 ;;
  esac
  _page=1
  jq -n '[]' > "$_tmp"
  while :; do
    _pg=$(mktemp)
    _glab_read api "projects/$PM_PROJ/issues?labels=needs-human&state=opened&per_page=100&page=$_page" \
      > "$_pg" || { rm -f "$_tmp" "$_pg" 2>/dev/null; return 2; }
    _got=$(jq 'length' < "$_pg" 2>/dev/null) || { rm -f "$_tmp" "$_pg" 2>/dev/null; return 2; }
    jq -s '.[0] + .[1]' "$_tmp" "$_pg" > "$_tmp.n" 2>/dev/null \
      || { rm -f "$_tmp" "$_tmp.n" "$_pg" 2>/dev/null; return 2; }
    mv "$_tmp.n" "$_tmp" || { rm -f "$_tmp" "$_tmp.n" "$_pg" 2>/dev/null; return 2; }
    rm -f "$_pg" 2>/dev/null
    [ "$_got" -lt 100 ] && break
    [ "$(jq 'length' < "$_tmp" 2>/dev/null)" -ge "$_limit" ] && break
    _page=$((_page + 1))
  done
  # Cap to PM_LIMIT as well, because each row costs a request.
  # _ids is created first so cleanup never expands it unset under set -u.
  _ids=$(mktemp)
  jq --argjson n "$_limit" '.[0:$n]' < "$_tmp" > "$_tmp.c" 2>/dev/null \
    && mv "$_tmp.c" "$_tmp" || {
    rm -f "$_tmp" "$_tmp.c" "$_ids" 2>/dev/null; return 2; }
  # Deduped to avoid repeat notes calls.
  jq -r '[.[].iid] | unique_by(.) | .[]' < "$_tmp" > "$_ids" 2>/dev/null || {
    rm -f "$_tmp" "$_ids" 2>/dev/null; return 2; }

  # One object per line, slurped once, to avoid quadratic rewrites.
  _out=$(mktemp)
  : > "$_out"
  while IFS= read -r _iid; do
    [ -n "$_iid" ] || continue
    _notes=$(mktemp)
    # A failed read must not look like "nobody replied".
    _glab_read api "projects/$PM_PROJ/issues/$_iid/notes?per_page=100" > "$_notes" || {
      rm -f "$_tmp" "$_out" "$_ids" "$_notes" 2>/dev/null; return 2; }
    jq -c --slurpfile notes "$_notes" --argjson iid "$_iid" '
      # first() gives one row even if the list repeats an iid.
      first(.[] | select(.iid == $iid)) as $i
      | { number: $i.iid,
          title: ($i.title // ""),
          comments: [ $notes[0][]
                      | select((.system // false) | not)
                      | { author: { login: (.author.username // "") },
                          body: (.body // ""),
                          createdAt: .created_at, id: .id } ]
                    | sort_by(.createdAt, .id) }' < "$_tmp" >> "$_out" 2>/dev/null || {
      rm -f "$_tmp" "$_out" "$_ids" "$_notes" 2>/dev/null; return 2; }
    rm -f "$_notes" 2>/dev/null
  done < "$_ids"
  jq -s '.' < "$_out" || {
    rm -f "$_tmp" "$_out" "$_ids" 2>/dev/null; return 2; }
  rm -f "$_tmp" "$_out" "$_ids" 2>/dev/null
}

# The dependency graph is GitLab issue links; blocking links need a paid licence.
# relates_to is no substitute because it has no direction.

# The links endpoint takes the iid; still look it up so a missing issue fails here.
provider_issue_id() {
  _n=${1:?}; _repo=${2:-}
  _glab_project "$_repo" || return 1
  _tmp=$(mktemp)
  _glab_read api "projects/$PM_PROJ/issues/$_n" > "$_tmp"
  _rc=$?
  [ "$_rc" -eq 0 ] || { rm -f "$_tmp" 2>/dev/null; return "$_rc"; }
  jq -r '.iid // empty' < "$_tmp"
  _rc=$?
  rm -f "$_tmp" 2>/dev/null
  return $_rc
}

# A.links shows is_blocked_by with .iid = the blocker; the blocker's own side shows blocks.
# The POST response describes the far end, so do not trust it for direction.
provider_blocked_by() {
  _n=${1:?}; _repo=${2:-}
  _glab_project "$_repo" || return 1
  _tmp=$(mktemp)
  _glab_read api "projects/$PM_PROJ/issues/$_n/links" > "$_tmp"
  _rc=$?
  [ "$_rc" -eq 0 ] || { rm -f "$_tmp" 2>/dev/null; return "$_rc"; }
  jq -r '.[] | select(.link_type == "is_blocked_by") | .iid' < "$_tmp"
  _rc=$?
  rm -f "$_tmp" 2>/dev/null
  return $_rc
}

# Without blocking links this fails loudly; never downgrade to relates_to.
provider_link() {
  _n=${1:?}; _blocker=${2:?}; _repo=${3:-}
  _glab_project "$_repo" || return 1
  _target=$(printf '%s' "$PM_PROJ" | sed 's|%2F|/|g')
  # -F sends target_issue_iid as the integer the API declares.
  _glab_write api --method POST "projects/$PM_PROJ/issues/$_n/links" \
     -f target_project_id="$_target" -F target_issue_iid="$_blocker" \
     -f link_type=is_blocked_by
  [ -z "$PROVIDER_ERR" ]
}

# DELETE takes the link's own id, so look the edge up first.
provider_unlink() {
  _n=${1:?}; _blocker=${2:?}; _repo=${3:-}
  # Validate before any network call or temp file.
  case "$_blocker" in
    ''|*[!0-9]*) PROVIDER_ERR="blocker must be an issue number, got: $_blocker"; return 1 ;;
  esac
  _glab_project "$_repo" || return 1
  _tmp=$(mktemp)
  _glab_read api "projects/$PM_PROJ/issues/$_n/links" > "$_tmp" || {
    rm -f "$_tmp" 2>/dev/null; return 1; }
  _lid=$(jq -r --argjson b "$_blocker" '
    .[] | select(.iid == $b and .link_type == "is_blocked_by") | .issue_link_id' \
    < "$_tmp" 2>/dev/null | head -1)
  rm -f "$_tmp" 2>/dev/null
  [ -n "$_lid" ] || { PROVIDER_ERR="no is_blocked_by link from #$_n to #$_blocker"; return 1; }
  _glab_write api --method DELETE "projects/$PM_PROJ/issues/$_n/links/$_lid"
  [ -z "$PROVIDER_ERR" ]
}

# Probe the links endpoint itself, since the issue list is readable anonymously.
# It needs an issue, so with no open issue the answer is "not supported".
# PM_ASSUME_DEPS overrides the probe.
provider_supports_deps() {
  [ -n "${PM_ASSUME_DEPS:-}" ] && return "${PM_ASSUME_DEPS}"
  _glab_project "${1:-}" || return 1
  _tmp=$(mktemp)
  _glab_read api "projects/$PM_PROJ/issues?per_page=1&state=opened" > "$_tmp" || {
    rm -f "$_tmp" 2>/dev/null; return 1; }
  _iid=$(jq -r '.[0].iid // empty' < "$_tmp" 2>/dev/null)
  rm -f "$_tmp" 2>/dev/null
  [ -n "$_iid" ] || return 1
  _glab_read api "projects/$PM_PROJ/issues/$_iid/links" >/dev/null 2>&1
}
