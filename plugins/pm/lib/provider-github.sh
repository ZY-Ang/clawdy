# The GitHub provider. Each backend implements these functions; see PROVIDERS.md.
# Normalised issue:
#   { number, title, state, labels: [string], createdAt, updatedAt,
#     comments: [{author, body}], blockedBy: [number] }
# A field the backend cannot supply is an empty array, never absent.

# PROVIDER_ERR keeps the backend's own diagnostic for the caller to print.
PROVIDER_ERR=""

# _gh_write <args...> -- run gh, discard stdout, keep stderr in PROVIDER_ERR.
_gh_write() {
  PROVIDER_ERR=$(gh "$@" 2>&1 >/dev/null)
}

# _gh_read <args...> -- run gh, stdout passes through, stderr into PROVIDER_ERR.
# stdout is the payload, so stderr goes through a temp file.
_gh_read() {
  _pe=${TMPDIR:-/tmp}/pm-provider.$$.err
  gh "$@" 2>"$_pe"
  _prc=$?
  PROVIDER_ERR=$(cat "$_pe" 2>/dev/null || :)
  rm -f "$_pe" 2>/dev/null || :
  return $_prc
}

provider_name() { printf 'github'; }

# The glyph that references a code-review item on this backend.
provider_pr_ref_mark() { printf '#'; }

provider_available() { command -v gh >/dev/null 2>&1; }

# Older GHES has no blockedBy field.
# The probe must use the target repo, or a failure elsewhere silently drops dependencies.
provider_supports_deps() {
  [ -n "${PM_ASSUME_DEPS:-}" ] && return "${PM_ASSUME_DEPS}"
  _repo=${1:-}
  # shellcheck disable=SC2086
  gh issue list --limit 1 ${_repo:+--repo "$_repo"} --json number,blockedBy >/dev/null 2>&1
}

provider_issues() {
  _repo=${1:-}
  _fields=number,title,state,labels,createdAt,updatedAt,comments

  # Asking for an unsupported field fails the whole call, so fall back without it.
  if provider_supports_deps "$_repo"; then
    # shellcheck disable=SC2086
    gh issue list --state open --limit "${PM_LIMIT:-500}" \
       ${_repo:+--repo "$_repo"} --json "$_fields",blockedBy 2>/dev/null && return 0
  fi
  # shellcheck disable=SC2086
  gh issue list --state open --limit "${PM_LIMIT:-500}" \
     ${_repo:+--repo "$_repo"} --json "$_fields" 2>/dev/null
}

# The claim half. The writes report failure.

provider_issue() {
  _n=${1:?}; _repo=${2:-}
  # shellcheck disable=SC2086
  gh issue view "$_n" ${_repo:+--repo "$_repo"} \
     --json number,title,state,labels,body 2>/dev/null
}

provider_comment() {
  _n=${1:?}; _body=${2:?}; _repo=${3:-}
  # shellcheck disable=SC2086
  printf '%s' "$_body" | _gh_write issue comment "$_n" ${_repo:+--repo "$_repo"} --body-file -
}

# $3 is add|remove. Labels are not created here.
provider_label() {
  _n=${1:?}; _label=${2:?}; _op=${3:?}; _repo=${4:-}
  case "$_op" in
    add)    # shellcheck disable=SC2086
            _gh_write issue edit "$_n" ${_repo:+--repo "$_repo"} --add-label "$_label" ;;
    remove) # shellcheck disable=SC2086
            _gh_write issue edit "$_n" ${_repo:+--repo "$_repo"} --remove-label "$_label" ;;
    *) return 2 ;;
  esac
}

provider_open_draft_pr() {
  _branch=${1:?}; _title=${2:?}; _body=${3:?}; _base=${4:?}; _repo=${5:-}
  # A here-doc, because a pipe would run _gh_read in a subshell and drop PROVIDER_ERR.
  # shellcheck disable=SC2086
  _gh_read pr create --draft --head "$_branch" --base "$_base" \
     --title "$_title" --body-file - ${_repo:+--repo "$_repo"} <<EOF
$_body
EOF
}

# Empty output means no open PR; non-zero means gh could not be asked.
provider_find_pr() {
  _branch=${1:?}; _repo=${2:-}
  _tmp=${TMPDIR:-/tmp}/pm-github.$$.json
  # shellcheck disable=SC2086
  _gh_read pr list --head "$_branch" --state open --json number \
    ${_repo:+--repo "$_repo"} > "$_tmp" || { rm -f "$_tmp"; return 1; }
  jq -r '.[0].number // empty' < "$_tmp" 2>/dev/null
  _rc=$?
  rm -f "$_tmp"
  return "$_rc"
}

# provider_pr_activity <branch> [repo] -> "<draft>\t<updatedAt>" for the open PR, or nothing.
# gh output is captured before jq so a gh failure is not read as "no PR".
provider_pr_activity() {
  _branch=${1:?}; _repo=${2:-}
  # shellcheck disable=SC2086
  _out=$(gh pr list --head "$_branch" --state open --json isDraft,updatedAt \
           ${_repo:+--repo "$_repo"} 2>/dev/null) || return 1
  printf '%s' "$_out" | jq -r '.[0] // empty | "\(.isDraft)\t\(.updatedAt)"'
}

# The dependency graph. GitHub takes the issue number in the URL but the numeric id
# in the body, so provider_issue_id looks it up.

provider_issue_id() {
  _n=${1:?}; _repo=${2:-}
  _r=${_repo:-$(gh repo view --json nameWithOwner --jq .nameWithOwner 2>/dev/null)}
  [ -n "$_r" ] || return 1
  _gh_read api "repos/$_r/issues/$_n" --jq .id
}

provider_blocked_by() {
  _n=${1:?}; _repo=${2:-}
  _r=${_repo:-$(gh repo view --json nameWithOwner --jq .nameWithOwner 2>/dev/null)}
  [ -n "$_r" ] || return 1
  _gh_read api "repos/$_r/issues/$_n/dependencies/blocked_by" --jq '.[].number' 
}

provider_link() {
  _n=${1:?}; _blocker_id=${2:?}; _repo=${3:-}
  _r=${_repo:-$(gh repo view --json nameWithOwner --jq .nameWithOwner 2>/dev/null)}
  [ -n "$_r" ] || return 1
  # -F, not -f: -f sends a string and this endpoint requires an integer.
  _gh_write api --method POST "repos/$_r/issues/$_n/dependencies/blocked_by" \
     -F issue_id="$_blocker_id"
}

provider_unlink() {
  _n=${1:?}; _blocker_id=${2:?}; _repo=${3:-}
  _r=${_repo:-$(gh repo view --json nameWithOwner --jq .nameWithOwner 2>/dev/null)}
  [ -n "$_r" ] || return 1
  _gh_write api --method DELETE "repos/$_r/issues/$_n/dependencies/blocked_by/$_blocker_id"
}

# Creating and closing.

# provider_create_issue <repo> <title> [label ...] -> URL on stdout
# The body arrives on stdin, so its size and characters are not an argv problem.
provider_create_issue() {
  _repo=${1:-}; _title=${2:?}; shift 2
  # Rebuild "$@" from the labels as --label pairs.
  set -- $(for _l in "$@"; do printf -- '--label\n%s\n' "$_l"; done)
  # shellcheck disable=SC2086
  _gh_read issue create --title "$_title" --body-file - "$@" ${_repo:+--repo "$_repo"}
}

# Best-effort: an existing label is not an error.
provider_ensure_label() {
  _label=${1:?}; _repo=${2:-}
  # shellcheck disable=SC2086
  gh label create "$_label" ${_repo:+--repo "$_repo"} >/dev/null 2>&1 || true
  return 0
}

# $2 is the close reason. GitHub takes completed, not planned or duplicate.
provider_close_issue() {
  _n=${1:?}; _reason=${2:-}; _repo=${3:-}
  PROVIDER_CLOSE_REASON_APPLIED=0
  # gh wants a space in "not planned", so turn _ and - into spaces.
  _r=$(printf '%s' "$_reason" | tr '_-' '  ')
  if [ -n "$_r" ]; then
    # shellcheck disable=SC2086
    if _gh_write issue close "$_n" ${_repo:+--repo "$_repo"} --reason "$_r"; then
      PROVIDER_CLOSE_REASON_APPLIED=1
      return 0
    fi
  fi
  # If the reason is rejected, close without it; PROVIDER_CLOSE_REASON_APPLIED stays 0.
  # shellcheck disable=SC2086
  _gh_write issue close "$_n" ${_repo:+--repo "$_repo"}
}

provider_issue_labels() {
  _n=${1:?}; _repo=${2:-}
  # shellcheck disable=SC2086
  _gh_read issue view "$_n" ${_repo:+--repo "$_repo"} --json labels -q '.labels[].name'
}

# provider_needs_human <repo> -> open issues awaiting a person, with comments, as JSON
provider_needs_human() {
  _repo=${1:-}
  # shellcheck disable=SC2086
  _gh_read issue list --label needs-human --state open \
     --json number,title,comments,updatedAt --limit "${PM_LIMIT:-100}" \
     ${_repo:+--repo "$_repo"}
}

# provider_is_triaged <issue-json> -> 0 triaged, 1 not, 2 cannot tell
# A backend with mandatory priority fields cannot infer triage from their presence.
# A caller that gets 2 must say so rather than rank by priorities nobody may have chosen.
provider_is_triaged() {
  _issue=${1:?}
  command -v jq >/dev/null 2>&1 || return 2
  printf '%s' "$_issue" | jq -e '
    [ .labels[]? | (if type == "object" then .name else . end) | strings ] as $l
    | ($l | any(startswith("priority-")))
      and ($l | any(startswith("urgency-")))
      and ($l | any(startswith("size-")))
  ' >/dev/null 2>&1 && return 0
  # jq exits 1 for false; any other failure means the question was not asked.
  case $? in
    1) return 1 ;;
    *) return 2 ;;
  esac
}
