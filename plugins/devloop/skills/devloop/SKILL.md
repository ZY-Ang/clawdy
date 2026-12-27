---
name: devloop
description: Work pull requests unattended without stalling — prove a PR is ready before asking for review, answer review threads only after the fix is pushed, schedule with something that outlives the session, and know when to merge or ask. Use when running a loop, babysitting a PR, waiting on CI, or when work appears stuck.
user-invocable: true
---

# devloop

If a command here is not on your `PATH`, run it from `../../bin/`, relative to this file.

## The loop, per change

1. Work on a branch, in its own `git worktree`. Other agents may be editing the same checkout.
2. Commit, push and open the PR without asking. A change on a local branch helps nobody.
3. After every push, run `pr-watch <n> --wait` in the background. It can block until CI settles.
4. Fix what it names, push, and run it again until it exits `0`.
5. Answer review threads only after the fix is pushed.
6. While CI runs, start the next issue. Idle and stuck look the same from outside.

Independent issues go to subagents, one worktree and one branch each. Serialise only when one
change needs another, or both touch the same lines.

## Ready is a checked claim

Say "ready for review" or "ready to merge" only when `pr-watch` prints it. A human who opens a PR
that is not ready stops trusting the words.

```bash
pr-watch                # the PR for the current branch
pr-watch 14 --wait      # block until checks settle, then judge
pr-watch --all          # every open PR you own; cannot be combined with --wait
```

| Exit | Meaning |
| --- | --- |
| `0` | nothing left on your side: `READY TO MERGE`, or `READY FOR REVIEW` when only a human is missing |
| `1` | not ready; it prints the reason and the fix |
| `2` | could not tell — never treat this as a pass |

An open review thread changes the verdict:

| Open threads | Verdict |
| --- | --- |
| none | `READY TO MERGE`, if everything else passes |
| written only by agents or bots | not ready: fix it, reply with the commit, resolve it |
| a person wrote in it, or it is flagged for one | `READY FOR REVIEW` at most, with each thread listed |

Bots are accounts the host marks as bots, plus the logins in `PR_WATCH_BOTS` (comma-separated).

`mergeStateStatus` says what to do next:

| Value | Do |
| --- | --- |
| `BEHIND` | merge the base in, push, wait for CI. No permission needed |
| `DIRTY` | resolve the conflicts |
| `UNSTABLE` | a check is failing or running; fix it or wait |
| `BLOCKED` | ready for review if only a review is missing; otherwise name the missing check or ruleset |
| `UNKNOWN` | the host is still computing; ask again |

- **A verdict expires when the base moves**, because that turns the PR `BEHIND`. Check again after
  anything merges to the base.
- **When a human says it cannot be merged, diagnose; do not repeat the verdict.** Their button is
  newer than your check.
- **Open the PR ready, not as a draft**, once the work is done. A draft is not a request. Use a
  draft for work that is stacked, unfinished or a spike, and say which in the description.

## Which repository, which host

`pr-watch` reads `PR_WATCH_REPO` or `--repo owner/name`. Without either it uses the current
directory's remote, so a drifted working directory reports on somebody else's pull requests.

Point it at another host with `PR_WATCH_PROVIDER=/path/to/provider`, an executable with these verbs:

| Verb | Returns |
| --- | --- |
| `view [<id>]` | one PR as JSON; no id means the current branch |
| `list` | ids of your open PRs, one per line |
| `mark` | optional: `#` or `!`, the character that references a PR |
| `wait <id>` | optional: block until checks settle; any failure falls back to polling `view` |

A provider must:

- **Exit non-zero for a verb it does not know.** An empty exit `0` from `list` reads as "no open PRs".
- **Emit every field in `FIELDS` (`bin/pr-watch`), empty rather than absent.** A missing
  `statusCheckRollup`, `isDraft` or `reviewDecision` reads as green.
- **Send `reviewThreads`:** `[{isResolved, path, comments: [{author, isBot, body}]}]`, oldest comment
  first. Without it the verdict stops at `READY FOR REVIEW`.
- **Derive `BEHIND`** by comparing the recorded base sha with the base's tip, if the host has no field for it.
- **Not prompt.** Stdin is closed, so a prompt gets EOF.

`PR_WATCH_INTERVAL` (30s) and `PR_WATCH_TIMEOUT` (1800s) tune the polling. Three failed polls in a
row end the wait.

### Gitea

Use `tea`, Gitea's CLI (v0.16.0 or later), for pull request work. Sign in with `tea login add`; outside
a clone, add `--repo owner/repo`.

```bash
tea pulls create --base main --head <branch> --title "..." --description-file body.md
tea pulls 14                      # view; tea pulls list --state all
tea pulls review-comments 14      # inline comments with their ids
tea pulls reply 14 41 < reply.md  # reply in the thread that holds comment 41
tea pulls resolve 37              # or unresolve; 37 is the thread's first comment
```

- **Answer a thread with `reply`.** A new review (`review`, `approve`, `reject`) opens new threads and
  leaves the old one unanswered.
- **Pass bodies as files.** `tea` reads stdin whenever it is not a terminal, so a reply typed as an
  argument needs `</dev/null`.
- **Resolve the thread's first comment.** Gitea reads a thread's state from that one.
- **Do not script `tea api`.** It exits `0` on an HTTP error.

`pr-watch` and `gitea-api` need `GITEA_URL` and `GITEA_TOKEN`, plus `curl` and `jq`. Use `gitea-api` for
what `tea` does not cover:

```bash
PR_WATCH_PROVIDER=pr-watch-gitea pr-watch 14
gitea-api repos/{o}/{r}/pulls/{n}                        # like `gh api`; path is under /api/v1
gitea-api repos/{o}/{r}/pulls/{n}/reviews/{id}/comments
gitea-api repos/{o}/{r}/commits/{sha}/status
gitea-api -X POST repos/{o}/{r}/pulls --input pr.json    # base, head, title, body
gitea-api -X POST repos/{o}/{r}/pulls/{n}/comments/{id}/replies --input reply.json   # body
gitea-api -X POST repos/{o}/{r}/pulls/comments/{id}/resolve   # or /unresolve; no {n}
```

- `gitea-api` exits `0` on 2xx, `1` on an HTTP error, `2` when it could not ask. Lists are paged:
  `?page=N&limit=50`.
- A title starting `WIP:` or `[WIP]` is Gitea's draft. `tea pulls create --draft` adds it.
- `warning` counts as failing and `skipped` as passing, as in Gitea's own merge gate.
- `APPROVED` needs as many official approvals as the base branch requires, and at least one.

## Review threads

- **Never reply "will fix".** Change, commit, push, then reply. Read a day later, a promise looks
  like a finished fix.
- **Your marked reply must be the last comment.** A later comment reopens the thread, so re-read
  threads you already answered.
- **Threads come before CI.** A green run proves nothing while feedback is open.
- **Only agents in the thread:** fix it or say why it is a non-issue, then resolve it on the host.
- **A person in the thread:** fix it and reply, but never resolve it. Resolving takes away their
  chance to disagree.
- **A finding that contradicts an instruction or a recorded decision:** reply with the conflict,
  leave it open, and add a line `needs-human: <decision>`. `pr-watch` reads that flag only in the
  thread's last comment, and only with the agent mark.

Every reply and PR description carries the agent mark. `reply-issue` adds it; `gh` does not.

## PR descriptions

Say what changed, how you know it works, and what you did not check. Put the rest in `<details>`.

```bash
pr-desc-check body.md                                # before posting
gh pr view 12 --json body -q .body | pr-desc-check   # after: what actually rendered
```

The limit is 12 prose lines and 4000 characters outside `<details>`. Bullets, headings, tables and
code are not prose. Check the posted body too: the GitHub MCP tools strip the `<details>` tags from
a PR body and keep the text. Long evidence can go in a comment, where the tags survive.

## Merge or ask

Find out once whether you may merge in this repository, and record the answer in its `AGENTS.md` or
`CLAUDE.md`. Until you know, stop at ready and start the next issue. The absence of a block proves
nothing: a pre-push hook does not cover `gh pr merge`, and a ruleset may not be enforced.

Where you may merge:

- **Merge without asking** when it is routine and reversible: dependency bumps, lint, docs,
  test-only changes, anything already agreed.
- **Ask first** for new behaviour, security or access rules, migrations, deletions, production
  config, breaking changes, or a review comment you settled by judgement.
- **Unsure?** Ask. A review round costs less than a revert.

Also ask before force-pushing over someone else's commits or rewriting published history.

## Never block on a human

Once work has started, never ask inline. An inline question has no timeout and is lost with the
session. File it with `ask-async`, take the most reasonable reading, say which, and carry on.

A `needs-human` issue is blocked only until a human replies, whatever the label says.
`check-replies` finds the answered ones.

## Each tick

1. Re-arm the timer first. A tick that dies halfway has then already scheduled the next one.
2. Run `pr-watch --all`. Do not wait for a notification: some subscriptions report a green run,
   others report only failures.
3. Fix red checks from the failing job's log. If it also fails on the base branch, say so instead of
   absorbing it into the PR.
4. Answer review threads.
5. Run `check-replies`, then `backlog-queue`, and take the next items with `backlog-claim <n>`.
   Without a claim, two sessions pick the same top item.

Set the interval to about one full CI run. Shorter only re-reads pending checks; longer leaves green
PRs waiting.

## Schedule with something that outlives the session

Run `loop-env` to see what this machine can schedule. A `crontab` with no daemon accepts the entry
and never fires it.

| Mechanism | Survives the session exiting | Survives it going idle |
| --- | --- | --- |
| `/loop` (`CronCreate`) | no | no |
| a background task, such as `pr-watch <n> --wait` | no | yes |
| `Monitor` | no | yes, until it expires (30 minutes at most), then re-arm |
| `send_later`, re-armed every tick | yes | yes |
| `loop-ctl` (launchd, cron, systemd) | yes | yes |

- `/loop` is for a loop you are watching. Its jobs live in memory and expire after 30 days.
- `send_later` delivers only if the session can resume. On a `bridge` session (`get_session()` →
  `environment_kind`) the local process must still be running, so check its restart policy.
- Confirm `send_later` with `list_triggers()`: a server-side message is listed there.
- Add an hourly `create_trigger` as a watchdog. It notices when the chain breaks.
- `loop-ctl` on a laptop needs `--caffeinate`, because a sleeping Mac does not fire timers. Run
  `loop-ctl doctor` after installing.
- `loop-run` warns the agent when ticks were missed. Then re-read state from the API, not memory.

Say which mechanism you chose and what it does not cover.

## Watch every open PR

If the session can subscribe to PR activity, subscribe. Otherwise run a `Monitor` that polls every
minute or two and prints one line per id it has not seen:

- `issues/{n}/timeline`, `pulls/{n}/reviews`, `pulls/{n}/comments` and
  `commits/{sha}/check-runs`. The timeline alone misses inline comments and some reviews.
- `git/refs/heads/<base>`. The base moving makes the PR `BEHIND` and sends no event on the PR.

Record the existing ids before the first poll, or it replays the past as new events.

## Fix the class, not the instance

Before calling a bug fixed, search for every other place with the same property.

Make test commands start what they depend on. A sandbox can stop a database between two commands,
and the refused connection looks like a regression.
