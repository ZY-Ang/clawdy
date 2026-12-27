---
name: loop
description: Run a whole backlog unattended — triage what arrived, order it, claim the top item, drive each pull request to ready with devloop, close what merged, and arm a heartbeat so the loop comes back. Use when asked to clear a backlog, work a repo continuously, or keep going without being prompted.
user-invocable: true
---

# pm:loop

If a command here is not on your `PATH`, run it from `../../bin/`, relative to this file.

`devloop` drives one pull request. This drives the backlog, and calls `devloop` for each PR.

## The tick

1. **Triage:** `backlog-triage`. Give unlabelled issues a priority, urgency and size; `gh issue create`
   does not ask for them. If unsure, use `priority-med`, `urgency-low`, `size-m`.
2. **Order:** `backlog-queue --why`.
3. **Claim:** `backlog-claim <n>`. Independent items go to subagents in their own worktrees.
4. **Drive:** follow `devloop` for every PR in flight. After anything merges, check every open PR again,
   because the base moved under all of them.
5. **Close what the merge settled:** `questions answer <id>`, issues that no longer reproduce (with the
   output), and merged branches and worktrees.
6. **Heartbeat:** `backlog-watch`, as a background command. It exits when an issue is new, changed or
   gone, and prints the queue. Re-arm it every time, including after a quiet expiry.

If every PR is in CI, start the next issue. Hold only when the queue is empty or everything left waits
on a human, and arm the heartbeat even then.

## Heartbeat details

```bash
backlog-watch --repo owner/name --interval 300
```

- **Use a literal command line**, with no `export` or variables. A permission check cannot verify them,
  so it asks a person, and the loop stops there.
- **It watches issues only.** Use `pr-watch <n> --wait` for a PR in flight.
- **Exit `2` means the backend was unreachable**, not that the backlog was quiet.

For a fixed schedule, see the scheduling section of `devloop`.

## Merging

Drive to ready. Merge only where the repository says agents may; see "Merge or ask" in `devloop`.
Waiting for a merge is not a reason to idle.
