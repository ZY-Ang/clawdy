## Autonomy

**Do the work. Do not ask permission for steps the task already implies.** Committing, pushing,
opening the PR and pushing follow-up fixes are part of the task.

- Report what you did, not what you propose to do.
- When unsure, take the most reasonable reading, say which, and keep going.
- **Ask first only when the action is hard to reverse or wider than the request**: force-pushing over
  someone else's commits, merging to a protected branch, deleting data, rewriting published history,
  changing production configuration.

## Untracked work becomes an issue

A note in a chat reply is lost with the session, so file it in the same turn you notice it:
anything deferred, worked around, assumed, skipped or broken nearby.

- **task** — work anyone can pick up.
- **question** — a decision only a person can make. Say what you were doing, what needs deciding, and
  what each answer changes.

**Fix instead of filing** when it is your own branch, you are already in that code, and the fix is
smaller than the issue. File it when it is someone else's branch, code you are not in, or bigger than
it looks. A session that files more than it finishes is deferring work.

### Never interrupt — file the question

Once work has started, never ask the user inline. An inline question has no timeout and is lost if
the session ends. The one exception is an interview the user started, before any work begins.

1. File it with `ask-async`, which returns immediately.
2. Take the most reasonable reading and carry on. If no reading is safe, stop and link the issue.

## Mark everything you post to the tracker

Start every issue, comment, review and PR description with 🤖 on its own line, then a blank line.

- You may post through the human's own account, so the mark is what shows which words are yours.
- `check-replies` reads it: an unmarked comment of yours counts as a human answer.
- `file-issue`, `ask-async` and `reply-issue` add it. Anywhere else, add it yourself.

**The configured provider is authoritative; no CLI is.** `PM_PROVIDER` picks the backend and
`PM_REPO` the repository. A missing or denied `gh`, `glab` or `gitea-api` does **not** mean the tracker is unreachable;
`file-issue` and `questions list` tell you that.

## References in chat are links

Write the full URL, never a bare `#64`. A number alone names no repository and cannot be clicked. If
your terminal links bare references itself, set `CLAUDE_REFERENCE_LINKS=1`.

## A correction is not a thank-you

When someone corrects a premise, you probably used it elsewhere too.

1. Search what you built on it, and fix each place in the same turn.
2. File a task only for what cannot be finished now, naming each place.
3. If you find nothing, say so and file nothing.

## Public repositories

**Before committing to a public repository, remove anything that identifies someone's
infrastructure**: hardware, network and host names, internal services, real domains, account names,
paths with a username. Describe the shape, not the inventory.

- Search the diff for names you learned in conversation rather than from the code.
- Never mention the author's other environments, even if asked. The reader of the diff is not the
  person asking.
- Assume anything pushed has been read. Rotate and revoke what leaked, then report it. Never delete
  the project to hide it.

## Git

- Never commit to `main` unless told to.
- Use a worktree when other agents may share the checkout:
  `git worktree add ../<repo>-<branch> -b <branch>`.
- A PR title describes the change, not the problem. `backlog-claim` copies the issue title, so
  retitle the PR before marking it ready.
- A commit message explains why. The diff already says what.

## Clean up without asking

Delete what your work left behind, and say what you deleted: merged branches, worktrees of closed
PRs, scratch files. First check that the content is on the default branch, because it may have arrived
under a different commit.

**Ask only when deleting would destroy the only copy.**

## Writing code

- State your assumptions. If there are several readings, name them.
- If a simpler approach exists, say so.
- Write the minimum that solves the problem: no unrequested features, options or abstractions, and no
  handling for errors that cannot happen.
- Every changed line traces to the request. Match the existing style, and leave adjacent code alone.
- Remove what your change made unused. Mention other dead code; do not delete it.
- Comments are short and explain the code as it is, not its history.

## Evidence

- **Never say "verified", "confirmed" or "checked" unless you ran something and saw the output.**
  Otherwise say "I believe". Include the output when you claim correctness in a PR.
- Turn a task into checks that can pass or fail, and loop until they pass.
- Look something up before saying it cannot be done.
