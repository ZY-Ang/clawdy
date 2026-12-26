# Writing a provider

A provider is one file, `lib/provider-<name>.sh`, that connects `pm` to a tracker. `PM_PROVIDER` picks
it; `github` is the default and the reference. `gitlab` (through `glab`) and `gitea` (through `curl`)
also ship.

`tests/seam.test.sh` fails if a command bypasses the provider.

## The contract

Implement `provider_name` and `provider_available`, plus whatever your tools use.

| Function | Returns | Used by |
| --- | --- | --- |
| `provider_name` | a word, for messages | everything |
| `provider_available` | `0` if reachable now | everything |
| `provider_pr_ref_mark` | `#` or `!`, the character that references a PR | `backlog-claim` |
| `provider_issues <repo>` | open issues, JSON array | `backlog-queue` `backlog-cluster` |
| `provider_issue <n> <repo>` | one issue, JSON | `backlog-claim` `backlog-release` |
| `provider_needs_human <repo>` | blocked issues with comments, oldest comment first | `check-replies` |
| `provider_create_issue <repo> <title> [label…]` | URL; body on stdin | `file-issue` `ask-async` |
| `provider_comment <n> <body> <repo>` | — | `reply-issue` `backlog-*` |
| `provider_label <n> <label> add\|remove <repo>` | — | `reply-issue` `backlog-*` |
| `provider_issue_labels <n> <repo>` | names, one per line | `reply-issue` |
| `provider_close_issue <n> <reason> <repo>` | — | `reply-issue` |
| `provider_ensure_label <label> <repo>` | always `0` | `file-issue` `ask-async` |
| `provider_supports_deps <repo>` | `0` if that repo has a dependency graph | `backlog-queue` |
| `provider_is_triaged <issue-json>` | `0` yes, `1` no, `2` cannot tell | ordering |
| `provider_blocked_by <n> <repo>` | blocker numbers | `backlog-link` |
| `provider_issue_id <n> <repo>` | the backend's own id | `backlog-link` |
| `provider_link` / `provider_unlink` | — | `backlog-link` |
| `provider_open_draft_pr` / `provider_find_pr` | URL / number | `backlog-claim` |
| `provider_pr_activity <branch> <repo>` | `<draft>\t<updatedAt>` of the open PR, or nothing | `backlog-triage` |

### The issue shape

```json
{ "number": 12, "title": "...", "state": "OPEN", "labels": ["task"],
  "createdAt": "...", "updatedAt": "...",
  "comments": [{ "author": "...", "body": "..." }],
  "blockedBy": [7, 9] }
```

- **Missing data is an empty array, never an absent key**, so consumers need no branch per backend.
- **Labels may be strings or objects.** Read them with
  `(if type == "object" then .name else . end)`; `(.name // .)` errors on a string.
- **`blockedBy` may hold integers or objects with `number`.** `gh` returns both.
- **Trim fractional seconds** before `fromdateiso8601`, which rejects them.
- **Comments are oldest first, without the tracker's own activity notes.** `check-replies` reads the
  last one to decide who spoke last.

## Rules

- **Unreachable is never a pass.** `0` ready, `1` not ready, `2` could not tell.
- **Probe the repository you were given**, not the current directory's. Otherwise links are dropped
  silently and the order is wrong.
- **Degrade when a feature is missing.** Without a dependency graph, order without that key.
- **A feature can depend on the licence.** GitLab returns `403` for blocking links on the free tier, so
  probe it; do not assume.
- **Never store a weaker link than the one asked for.** GitLab's `relates_to` has no direction, so the
  queue would read it as an order. Pass the error on instead.
- **Read a link back from the issue you mean.** GitLab's POST response describes it from the other end.
- **Put the backend's own error in `PROVIDER_ERR`.** The caller prints it.
- **Send the right JSON types.** `gh api -f` sends a string where an id must be a number, and a fixture
  cannot catch that.
- **`provider_is_triaged` returns `2`** when a chosen priority looks the same as a default. The caller
  must say so rather than present the order as chosen.

## Testing

| Variable | Replaces |
| --- | --- |
| `BACKLOG_ISSUES_JSON` | `provider_issues` |
| `BACKLOG_ISSUE_JSON` | `provider_issue` |
| `BACKLOG_DEPS_JSON` | the whole dependency graph |
| `BACKLOG_LINK_JSON` | `provider_blocked_by` |
| `CHECK_REPLIES_JSON` | `provider_needs_human` |
| `BACKLOG_NOW` | the clock; always set it, or ageing changes the result daily |

`STALE_HOURS`, `ESCALATE_DAYS`, `PM_LIMIT` and `PM_ASSUME_DEPS` are tunables.

Capture fixtures from a real response. A hand-written one repeats the author's misunderstanding.

```sh
PM_LIVE_REPO=owner/scratch sh tests/live.test.sh
```

This round trip files, links, claims, releases and closes real issues, and reads each one back. It
refuses a repository whose name lacks `scratch` (`PM_LIVE_FORCE=1` overrides). **Never point it at
GitHub**: automated issue and PR creation there may break its terms.

## Gitea

```sh
export PM_PROVIDER=gitea
export GITEA_URL=https://gitea.com
export GITEA_TOKEN=...                # issue and repository scope
```

A missing variable makes every tool exit `2` and name it. Forgejo is not tested.

| Behaviour | On Gitea |
| --- | --- |
| draft PRs | a `WIP: ` title prefix |
| dependencies | can be switched off per repo; `provider_supports_deps` checks |
| `blockedBy` in `provider_issues` | one request per open issue; `PM_ASSUME_DEPS=1` turns it off |
| labels | sent as numeric ids; a quoted id is silently dropped |
| close reasons | none |
| timestamps | server time zone, converted to `Z` |

Its fixtures come from the published API schema. The live round trip has not been run.

## Known limits

- One backend serves both issues and code review.
- An issue is identified by an integer.
- Priority, urgency and size are labels, even where the backend has fields for them.

The agent mark (🤖) exists because an agent can post under the human's own account. If your backend posts
as a separate user, use the author instead.
