---
name: tracker
description: File untracked work as issues, and ask the user questions asynchronously instead of blocking on them. Use whenever you would reach for AskUserQuestion mid-work, whenever something is deferred, worked around, noticed but not fixed, or needs a decision, and when the user asks what is outstanding.
user-invocable: true
---

# tracker

If a command here is not on your `PATH`, run it from `../../bin/`, relative to this file.

A note in a chat reply is lost with the session. File it in the same turn you notice it.

```bash
file-issue task "Retry logic is missing" --priority high --urgency low --size s

ask-async "Should deleted orders keep their invoice number?" \
  --blocked-on decision --irreversible "<why it cannot be undone>" \
  --context "Writing the delete path." \
  --option "Keep it|Invoices stay immutable, numbering gets gaps" \
  --option "Drop it|Clean numbering, but invoices become mutable" \
  --assume "Keeping it"
```

## Task or question

| You have | Use |
| --- | --- |
| work anyone can pick up | `file-issue task` |
| work that waits on a person and needs a long body | `file-issue task --needs-human` |
| a decision only a person can make, or access you lack | `ask-async` |
| a fact you cannot reach | no question: assume the safest reading, and file a task to confirm it |
| a choice you can undo | no question: pick one, say which, carry on |
| a small fix in code you are already changing, on your branch | no issue: fix it |

**Tasks** need `--priority`, `--urgency` and `--size`, because `backlog-queue` ranks on them.
`--severity data-loss-risk|security` and `--area <thing>` are optional.

**Questions** go only through `ask-async`; `file-issue question` refuses. It needs:

- `--blocked-on access|decision`. A `decision` also needs `--irreversible "<why>"`.
- `--assume`, what you will do meanwhile. Work continues, so there has to be a default.
- `--option "Label|Why"` where you can. A tick box gets answered from a phone; a paragraph waits.

Task bodies follow the PR description limit: 12 prose lines and 4000 characters outside `<details>`.

`questions` warns at three open questions or six open tasks from one session, because that many usually means
work is being deferred.

## Never ask inline once work has started

A hook refuses `AskUserQuestion`. An inline question has no timeout and is lost with the session. Plan
mode is allowed, because no edit can happen in it.

For an interview the user started:

```bash
interview-window open      # this session only; expires after 30 minutes
interview-window close
```

- `CLAUDE_INTERVIEW_WINDOW_MINUTES` changes the timeout.
- `CLAUDE_ALLOW_INTERRUPT=1` allows a single command.
- Without a session id the hook refuses, because it cannot tell whose window is open.

If you are stuck, file the question first, then stop and give its link.

## When a human answers

```bash
check-replies            # answered questions; exit 0 some, 1 none, 2 could not tell
```

An answer means the last comment has no agent mark. The issue is then workable, whatever its label says.

Replying on a `needs-human` issue must say what happens to the label. Otherwise your own marked reply
makes the issue look unanswered again.

| Flag | Use when |
| --- | --- |
| `--clears` | answered, still needed as work |
| `--closes --as completed\|not-planned\|duplicate` | answered, no longer needed |
| `--keeps "<why>"` | still waiting on a person |

```bash
reply-issue 33 "Done, on branch X" --clears
```

If the answer corrected you, also look for what else you built on the wrong premise. `--clears` settles
the label, not that.

`reply-issue` posts a top-level comment. To reply inside a review thread, use the host's API and add
the agent mark (🤖) yourself.

## Questions are saved to disk first

Every issue is written under `~/.claude/questions/` before the tracker is called, so an outage or an
expired token loses nothing.

| Exit | Meaning |
| --- | --- |
| `0` | filed |
| `3` | saved on disk only; carry on, and run `questions sync` later |
| `1` | neither worked |

```bash
questions                          # what is open or unsent
questions sync                     # file the unsent ones, in the repository they were asked in
questions answer q-7f3a "Keep them"
questions close  q-7f3a --reason superseded
questions prune  --older-than 30d  # answered and closed only, never open ones
questions --stale 7d
questions name "bring-up"          # label this session in listings
```

A hook lists this session's open questions when the user sends a message. If the message answers one,
record it before replying.

## Setup

The commands are on the Bash tool's `PATH`. If one is not found, call it by full path:
`$HOME/.claude/plugins/marketplaces/clawdy/plugins/pm/bin/<command>`.

`--dry-run` prints without posting. `--repo owner/name` files elsewhere. See the `backlog` skill for
`PM_PROVIDER`, `PM_REPO` and `PM_AGENT`.
