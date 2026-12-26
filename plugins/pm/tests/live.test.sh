#!/bin/sh
# A live round trip against a real backend, for wire-format bugs a fake cannot catch.
#
# PM_LIVE_REPO=owner/scratch sh plugins/pm/tests/live.test.sh
#
# PM_LIVE_REPO   throwaway repo, name must contain "scratch"; unset skips with exit 0
# PM_LIVE_FORCE  set to 1 to drop the "scratch" requirement
# PM_PROVIDER    backend to exercise, default github
#
# Do not run it against github.com, whose terms do not permit this automated traffic.
# It files and closes issues and a draft PR, and a run that dies leaves them behind.

set -u
HERE=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
BIN=$HERE/../bin
PM_LIB=$HERE/../lib

fails=0 ran=0
ok()  { ran=$((ran+1)); printf 'ok   %s\n' "$1"; }
bad() { ran=$((ran+1)); fails=$((fails+1)); printf 'FAIL %s\n' "$1"; [ -n "${2:-}" ] && printf '       %s\n' "$2"
        return 0; }

if [ -z "${PM_LIVE_REPO:-}" ]; then
  printf 'live.test: PM_LIVE_REPO is not set -- skipping.\n'
  printf '  set it to run the round trip against a throwaway repo:\n'
  printf '  PM_LIVE_REPO=owner/scratch sh plugins/pm/tests/live.test.sh\n'
  exit 0
fi

# This test closes issues, so refuse a repo that is not marked disposable.
case "$PM_LIVE_REPO" in
  *scratch*) ;;
  *) if [ "${PM_LIVE_FORCE:-0}" != 1 ]; then
       printf 'live.test: %s does not look like a throwaway repo.\n' "$PM_LIVE_REPO" >&2
       printf '  this test creates, links, claims and CLOSES issues in it.\n' >&2
       printf '  name a repo containing "scratch", or set PM_LIVE_FORCE=1 to proceed.\n' >&2
       exit 1
     fi ;;
esac

# A fixture variable in the environment would fake the run.
if [ -n "${BACKLOG_ISSUES_JSON:-}${BACKLOG_ISSUE_JSON:-}${BACKLOG_DEPS_JSON:-}${BACKLOG_LINK_JSON:-}${CHECK_REPLIES_JSON:-}" ]; then
  printf 'live.test: a fixture seam is set in the environment; a live run must not read fixtures\n' >&2
  exit 1
fi

case "${PM_PROVIDER:-github}" in
  gitlab) LIVE_CLI=glab ;;
  gitea)  LIVE_CLI=curl ;;
  *)      LIVE_CLI=gh ;;
esac
command -v "$LIVE_CLI" >/dev/null 2>&1 || {
  echo "live.test: PM_LIVE_REPO is set but $LIVE_CLI is not installed" >&2; exit 1; }
command -v jq  >/dev/null 2>&1 || { echo "live.test: jq is required" >&2; exit 1; }
command -v git >/dev/null 2>&1 || { echo "live.test: git is required" >&2; exit 1; }

# Keep scratch filings out of the local questions directory.
export CLAUDE_QUESTIONS_NO_PERSIST=1
# A push that cannot authenticate must fail, not hang on a prompt.
export GIT_TERMINAL_PROMPT=0

# Assertions go through provider_* so any backend can be tested.
. "$PM_LIB/load-provider.sh"
pm_load_provider || exit 1
provider_available || {
  echo "live.test: $(provider_name) is not reachable" >&2
  [ -n "${PROVIDER_ERR:-}" ] && printf '%s\n' "$PROVIDER_ERR" | sed 's/^/  /' >&2
  exit 1
}

# No provider function clones, so use the backend CLI.
TMP=${TMPDIR:-/tmp}/live-test.$$
mkdir -p "$TMP"
trap 'rm -rf "$TMP"' EXIT INT TERM
if [ "$(provider_name)" = gitea ]; then
  # Without a clone CLI, pass the token in an env-supplied header to keep it off argv and out of the config.
  GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=http.extraHeader
  GIT_CONFIG_VALUE_0="Authorization: Basic $(printf '%s:x-oauth-basic' "$GITEA_TOKEN" | base64 | tr -d '\n')"
  export GIT_CONFIG_COUNT GIT_CONFIG_KEY_0 GIT_CONFIG_VALUE_0
  git clone -q "${GITEA_URL%/}/$PM_LIVE_REPO.git" "$TMP/wt" 2>"$TMP/clone.err"
else
  "$LIVE_CLI" repo clone "$PM_LIVE_REPO" "$TMP/wt" 2>"$TMP/clone.err"
fi \
  && ok "cloned $PM_LIVE_REPO" \
  || { bad "clone failed" "$(cat "$TMP/clone.err" 2>/dev/null || true)"; exit 1; }

# An empty repo has an unborn HEAD, so give it a base commit.
if ! git -C "$TMP/wt" rev-parse --verify HEAD >/dev/null 2>&1; then
  ( cd "$TMP/wt"
    git config user.email live@test; git config user.name "live test"
    git commit -q --allow-empty -m "base: created by pm's live test"
    git branch -M main
    git push -q -u origin main ) \
    && ok "seeded the empty repo with a base commit" \
    || { bad "could not seed $PM_LIVE_REPO"; exit 1; }
fi

RUN=$$   # titles and the branch carry the PID, so reruns never collide
REPO=$PM_LIVE_REPO

# Run inside the scratch worktree, which claim pushes from and gh infers the repo from.
inwt() { ( cd "$TMP/wt" && "$@" ); }

# Read the number back through the provider, since the printed URL varies by backend.
issue_num() {
  provider_issues "$REPO" 2>/dev/null \
    | jq -r --arg t "$1" '.[] | select(.title == $t) | .number' | head -1
}

TITLE_A="live test task A $RUN"
TITLE_B="live test task B $RUN"

URL=$(inwt "$BIN/file-issue" task "$TITLE_A" \
        --priority low --urgency low --size s --repo "$REPO") \
  && ok "task A filed ($URL)" \
  || bad "file-issue task A"
A_NUM=$(issue_num "$TITLE_A")
[ -n "$A_NUM" ] && ok "task A reads back as #$A_NUM" || bad "task A did not read back"

URL=$(inwt "$BIN/file-issue" task "$TITLE_B" \
        --priority med --urgency low --size m --repo "$REPO") \
  && ok "task B filed ($URL)" \
  || bad "file-issue task B"
B_NUM=$(issue_num "$TITLE_B")
[ -n "$B_NUM" ] && ok "task B reads back as #$B_NUM" || bad "task B did not read back"

# Read labels back, since a filing can print a URL and still drop them.
lab=$(provider_issue_labels "$A_NUM" "$REPO" | sort | tr '\n' ' ')
case " $lab " in
  *" priority-low "*" size-s "*" task "*" urgency-low "*) ok "task A carries its axes and kind" ;;
  *) bad "task A's labels did not read back" "got: $lab" ;;
esac
lab=$(provider_issue_labels "$B_NUM" "$REPO" | sort | tr '\n' ' ')
case " $lab " in
  *" priority-med "*" size-m "*" task "*" urgency-low "*) ok "task B carries its axes and kind" ;;
  *) bad "task B's labels did not read back" "got: $lab" ;;
esac

inwt "$BIN/backlog-link" "$A_NUM" --blocked-by "$B_NUM" --repo "$REPO" >/dev/null \
  && ok "linked: #$A_NUM blocked by #$B_NUM" \
  || bad "backlog-link refused to link"

# Read the edge back from the backend.
blk=$(provider_blocked_by "$A_NUM" "$REPO")
[ "$blk" = "$B_NUM" ] && ok "the edge reads back: #$A_NUM is blocked by #$B_NUM" \
  || bad "the backend does not record the edge" "got: ${blk:-<nothing>}"

inwt "$BIN/backlog-link" "$A_NUM" --unblock "$B_NUM" --repo "$REPO" >/dev/null \
  && ok "unlinked: #$A_NUM no longer blocked by #$B_NUM" \
  || bad "backlog-link refused to unlink"
blk=$(provider_blocked_by "$A_NUM" "$REPO")
[ -z "$blk" ] && ok "and the edge is gone after unlink" \
  || bad "the unlink did not read back" "still blocked by: $blk"

BRANCH="live/$RUN"

inwt "$BIN/backlog-claim" "$A_NUM" --branch "$BRANCH" --repo "$REPO" >/dev/null \
  && ok "claimed #$A_NUM on $BRANCH" \
  || bad "backlog-claim failed"

provider_issue_labels "$A_NUM" "$REPO" | grep -qx claimed \
  && ok "the claim stuck the label" \
  || bad "the claimed label did not stick"

PR_NUM=$(provider_find_pr "$BRANCH" "$REPO")
[ -n "$PR_NUM" ] && ok "the draft PR exists (#$PR_NUM)" \
  || bad "no draft PR reads back for $BRANCH"

git -C "$TMP/wt" ls-remote --heads origin "refs/heads/$BRANCH" 2>/dev/null | grep -q . \
  && ok "the branch was really pushed" \
  || bad "the branch is not on the remote"

inwt "$BIN/backlog-release" "$A_NUM" \
      --reason "live test $RUN -- returning to the queue" --repo "$REPO" >/dev/null \
  && ok "released #$A_NUM" \
  || bad "backlog-release failed"
if provider_issue_labels "$A_NUM" "$REPO" | grep -qx claimed; then
  bad "the claimed label did not come off"
else
  ok "and the claim label is gone"
fi

QTITLE="live test question $RUN"
inwt "$BIN/ask-async" "$QTITLE" \
      --blocked-on access \
      --context "live test $RUN -- exercising the wire shape" \
      --option "yes|it works" --option "no|it does not" \
      --assume "yes -- this is a live test" \
      --repo "$REPO" >/dev/null \
  && ok "the question filed through ask-async" \
  || bad "ask-async failed"
Q_NUM=$(issue_num "$QTITLE")
[ -n "$Q_NUM" ] && ok "the question reads back as #$Q_NUM" || bad "the question did not read back"

provider_issue_labels "$Q_NUM" "$REPO" | grep -qx needs-human \
  && ok "it carries needs-human" \
  || bad "needs-human did not stick"

# The filed body must carry the agent mark, which the reply protocol reads.
nh=$(provider_needs_human "$REPO")
printf '%s' "$nh" | jq -e --argjson n "$Q_NUM" 'any(.[]; .number == $n)' >/dev/null 2>&1 \
  && ok "it appears in the needs-human feed" \
  || bad "provider_needs_human does not list it" "${nh:-<empty>}"
mk=$(provider_issue "$Q_NUM" "$REPO" | jq -r '.body // ""' 2>/dev/null)
case "$mk" in
  🤖*) ok "the filed body carries the agent mark" ;;
  *)   bad "the filed body is not agent-marked" "${mk:-<no body>}" ;;
esac

inwt "$BIN/check-replies" --repo "$REPO" --quiet >/dev/null 2>&1
rc=$?
[ "$rc" -eq 1 ] && ok "check-replies: nothing answered yet (exit 1)" \
  || bad "check-replies should report the question unanswered" "exit $rc"

inwt "$BIN/reply-issue" "$Q_NUM" "live test $RUN -- closing the question" \
      --closes --as not-planned --repo "$REPO" >/dev/null \
  && ok "the question closed through reply-issue" \
  || bad "reply-issue --closes failed on the question"
st=$(provider_issue "$Q_NUM" "$REPO" | jq -r '.state // empty')
[ "$st" = "CLOSED" ] && ok "it reads back CLOSED" || bad "the question did not close" "state: ${st:-<none>}"
if provider_issue_labels "$Q_NUM" "$REPO" | grep -qx needs-human; then
  bad "needs-human outlived the close"
else
  ok "and needs-human is gone"
fi

for n in "$A_NUM" "$B_NUM"; do
  inwt "$BIN/reply-issue" "$n" "live test $RUN -- closing" --closes --repo "$REPO" >/dev/null \
    && ok "closed #$n" \
    || bad "reply-issue --closes failed on #$n"
  st=$(provider_issue "$n" "$REPO" | jq -r '.state // empty')
  [ "$st" = "CLOSED" ] && ok "#$n reads back CLOSED" || bad "#$n did not close" "state: ${st:-<none>}"
done

# Close the claim's PR, for which the contract has no function.
case "$(provider_name)" in
  github)
    gh pr close "$PR_NUM" --repo "$REPO" --delete-branch >/dev/null 2>&1 \
      && ok "the claim's draft PR is closed and its branch deleted" \
      || bad "could not close the claim's draft PR -- close #$PR_NUM by hand" ;;
  gitlab)
    glab mr close "$PR_NUM" -R "$REPO" >/dev/null 2>&1 \
      && ok "the claim's draft MR is closed" \
      || bad "could not close the claim's draft MR -- close !$PR_NUM by hand" ;;
  gitea)
    printf '{"state":"closed"}' > "$TMP/close.json"
    _gitea_api PATCH "repos/$REPO/pulls/$PR_NUM" "$TMP/close.json" >/dev/null \
      && _gitea_api DELETE "repos/$REPO/branches/$BRANCH" >/dev/null \
      && ok "the claim's draft PR is closed and its branch deleted" \
      || bad "could not close the claim's draft PR -- close #$PR_NUM by hand" "$PROVIDER_ERR" ;;
  *) printf 'note: the claim protocol left the draft PR open -- the contract has no way to close one (see #56)\n' ;;
esac

echo "---"
if [ "$fails" -eq 0 ]; then echo "$ran passed"; else echo "$fails of $ran failed"; fi
exit $([ "$fails" -eq 0 ] && echo 0 || echo 1)
