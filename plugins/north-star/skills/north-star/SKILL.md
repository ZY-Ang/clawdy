---
name: north-star
description: Agree a goal with the user, write it down, wait for approval, then work towards it unattended on a heartbeat until it is provably reached. Only the user starts this.
user-invocable: true
disable-model-invocation: true
---

# North Star

Based on the [Ralph loop](https://ghuntley.com/ralph/): repeat the work, and keep progress in files and
the tracker so a fresh session can continue. This adds an approved goal, so the loop knows when to stop.

**Only the user starts this.** It runs for a long time and spends money.

## 1. Interview

Inline questions are allowed here and nowhere later. With `pm` installed, run `interview-window open`
first and `interview-window close` at the end.

Ask one at a time, and stop when you have all five:

1. **What does done look like?** Something observable from outside.
2. **How will we check it?** A command or a page to open, without a human.
3. **What is out of scope?** This stops the loop from wandering.
4. **What must never break?**
5. **How long, and how much money?**

## 2. Write `NORTH-STAR.md` in the repo root

```markdown
# North Star

## Done means
One paragraph.

## Checked by
- [ ] A command or observation, runnable without a human

## Out of scope

## Must not break

## Stop and ask if

## Budget
```

The loop ends when every "Checked by" box is ticked, so each one must be mechanical.

## 3. Wait for approval

Show the document and start nothing. If the user edits it, the edited version is the goal.

## 4. Loop

If the user is staying, `/loop` is enough. If not, use a timer that outlives the session; `devloop`
compares them.

```bash
loop-ctl install north-star --interval 20m --dir "$PWD" --caffeinate \
  --prompt 'work towards NORTH-STAR.md: check the queue, take anything not waiting on a human, and stop when every "Checked by" box is ticked'
loop-ctl doctor north-star
```

Set the interval to about one full CI run.

Each tick:

1. Re-arm the heartbeat first, so a tick that dies does not end the loop.
2. Poll open PRs, fix red CI, and answer review threads, as in `devloop`.
3. Run `check-replies`. An answered question is workable now: act on it, and settle its label.
4. Take the next items from `backlog-queue`.
5. File anything new. Questions go to `ask-async`; never interrupt.
6. Tick any "Checked by" box that now passes.

If the queue is empty, re-read the goal and file the next piece of work.

## 5. Stop

- every box is ticked
- something under "Must not break" broke
- a "Stop and ask if" condition is true
- the budget is spent
- three ticks in a row produced no merged PR and no new issue

Check `loop-ctl status` before calling it stuck. No ticks at all means the timer died.

Before stopping early, file a `needs-human` issue: what blocks it, what you tried, what would unblock it.
Then cancel the heartbeat and say that the loop ended, because a silent stop looks like a running loop.
