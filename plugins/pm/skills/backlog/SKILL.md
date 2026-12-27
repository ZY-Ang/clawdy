---
name: backlog
description: Decide what to work on next from a tracker, in an order that is the same every time — severity, then untriaged, priority, urgency, and how much other work each item unblocks. Use at the start of a loop tick, when picking up work, or when a backlog grows faster than it is cleared.
user-invocable: true
---

# backlog

If a command here is not on your `PATH`, run it from `../../bin/`, relative to this file.

```bash
backlog-queue              # what to work on, best first
backlog-queue --why        # the sort key, and any axis it had to guess
backlog-queue --blocked    # what is not ready, and why
backlog-claim 42           # branch, draft PR, `claimed` label
backlog-release 42 --reason "blocked on the DNS record"
```

Exit `0` something is ready, `1` nothing is, `2` could not tell. Read the status without a pipe:
after one, `$?` belongs to the last command.

## The order

Each key only breaks ties in the one above it. There are no weights, so the same input always gives
the same order.

| Key | Meaning |
| --- | --- |
| severity | `data-loss-risk` or `security` first |
| untriaged | missing priority, urgency or size. It needs classifying before it can be ranked |
| priority | the cost of never doing it. Rises one step every `ESCALATE_DAYS` (21), up to high |
| urgency | whether waiting makes it worse |
| dependents | how many issues it unblocks |
| size | small first |
| number | oldest first |

An issue is ready when it is open, not `claimed`, not a `finding`, has no open blocker, and is not
waiting on a human. `needs-human` blocks only until a person replies.

## Labels

- `priority-high|med|low`, `urgency-high|low`, `size-s|m|l` set the order.
- `data-loss-risk`, `security` set severity.
- `area-<thing>` groups work and does not affect the order.
- `needs-human`, `claimed`, `finding`, `agent-<name>` are written by the tools. A `finding` is a review
  comment on an unmerged branch, so it belongs to that work and never queues on its own.

## Claiming

`backlog-claim` pushes a branch, opens a draft PR, then adds the label.

- **The PR opens first**, so review findings have a thread to live in, and a label never hides an issue
  nobody is working on.
- **Your checkout is not switched.** Work from a worktree of `origin/<branch>`.
- **`--repo` must be the repository you are in**, because the branch is pushed to this checkout's
  `origin`.
- Claiming twice is safe.
- It refuses a closed issue, an unanswered `needs-human` one, another agent's, and a `size-l` one without
  `--force`, because a large claim blocks the issue for a long time.

`backlog-release` needs a reason, because the next session cannot work it out. It leaves the branch and
PR in place as a record of what was tried.

## Blockers

```bash
backlog-link 12 --blocked-by 7      # 12 waits for 7
backlog-link 12                     # what blocks 12
backlog-link 12 --unblock 7
```

The queue reads the tracker's own links, not sentences. Link each instance to the issue that fixes the
whole class, and that issue rises above them.

## Keeping the backlog usable

```bash
backlog-triage                 # every check; --only <check>, --quiet
backlog-cluster                # issues that touch the same file, so one branch can take them
backlog-cluster --unkeyed      # issues that name no file
```

| Check | Finds |
| --- | --- |
| `cycles` | issues that block each other, so no order works |
| `stale` | claims whose draft PR has not moved for `STALE_HOURS` (24) |
| `axes` | issues missing priority, urgency or size |
| `human` | `needs-human` labels that no longer match who is waited on |
| `orphans` | findings with no parent |
| `saturation` | one priority holding over `SATURATION_PCT` (50) of the queue, so it separates nothing |

Exit `0` clean, `1` something to fix, `2` could not tell.

### Close what is no longer real

| Shape | Evidence | `--as` |
| --- | --- | --- |
| already fixed | run the issue's own command | `completed` |
| its condition is met ("decide when X exists") | X exists; answer it | `completed` |
| superseded | link the successor | `duplicate` |
| wrong | say what the real cause was | `not-planned` |

Put the evidence in the closing comment. Without it, nobody can tell why the issue went away, and it
gets filed again.

```bash
reply-issue 5 "Reproduced on main: <command and output>" --closes --as completed
```

Not started is not stale. A fix on an unmerged branch closes when that branch merges.

## Settings

| Variable | Does |
| --- | --- |
| `PM_PROVIDER` | the backend: `github` (default), `gitlab` or `gitea` |
| `PM_REPO` | the repository. Unset, the current directory's remote decides, which may be the wrong one |
| `PM_AGENT` | your lane, when several agents share a tracker. `auto` uses this session's name |

A flag beats the variable. With `PM_AGENT` set, what you file is labelled `agent-<name>`, the queue
hides other agents' items (`--all` shows them), and `backlog-claim` refuses them. Unlabelled items stay
open to everyone.

`questions` and `interview-window` work with no tracker at all. To add a backend, see
[`lib/PROVIDERS.md`](../../lib/PROVIDERS.md).

## Testing the order offline

```bash
BACKLOG_ISSUES_JSON=issues.json BACKLOG_DEPS_JSON=graph.json BACKLOG_NOW=1787184000 backlog-queue --why
```

`BACKLOG_DEPS_JSON` replaces the issues' own links. Always set `BACKLOG_NOW`, or ageing changes the
result from day to day.
