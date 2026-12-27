---
name: opinionated-claude
description: Install working conventions into your CLAUDE.md or AGENTS.md — act without asking permission for implied steps, keep changes surgical, keep private infrastructure detail out of public repositories, and never claim something is verified without evidence. Use when an agent keeps asking permission, when setting up a new machine, or when the user runs /opinionated-claude.
user-invocable: true
---

# opinionated-claude

```bash
../../bin/opinionated-claude-install
```

The path is relative to this file. A user running it from a terminal needs the full path.

| Flag | Effect |
| --- | --- |
| *(none)* | writes `~/.claude/CLAUDE.md` |
| `--antigravity` | writes `~/.gemini/AGENTS.md`, which Antigravity reads |
| `--project` | writes `CLAUDE.md` at the root of the current repo, or `AGENTS.md` if that is the only one there |
| `--project --antigravity` | writes `AGENTS.md` at the root of the current repo |
| `--print` | prints the conventions, writes nothing |
| `--remove` | takes them back out |

The text goes between `<!-- BEGIN opinionated-claude -->` and `<!-- END opinionated-claude -->`.
Everything outside the markers is kept. Re-running replaces what is between them, so put your own
changes outside, or edit the plugin's `conventions.md` and re-install.

Claude Code reads `AGENTS.md` only when there is no `CLAUDE.md`, so adding a `CLAUDE.md` beside an existing
`AGENTS.md` would switch that file off.

## The hooks

These run in Claude Code only.

Four `Stop` hooks enforce the conventions agents forget most. Each refuses to end the turn:

| Hook | Refuses | Because |
| --- | --- | --- |
| `no-permission-asking` | "Want me to…?", "your call", "say the word" in the last ten lines | the turn stops until a human answers something the request already implied |
| `no-announced-work` | "Filing it now" with nothing done | nothing resumes a turn by itself, and the reader takes it as done |
| `no-unevidenced-claims` | "verified", "deployed", "done" in a turn with no tool call | nothing was observed |
| `no-bare-refs` | `#64` without a URL | it names no repository and cannot be clicked |

- Telling the human what to do next is allowed. So is a promise that names what will wake the turn, such
  as a monitor.
- `CLAUDE_ALLOW_ASKING=1` on a single command is for something irreversible or outside the request.
  Exporting it turns the hook off for good.
- `CLAUDE_REFERENCE_LINKS=1` turns off `no-bare-refs`, for terminals that link references themselves.
- Each hook explains itself in full once per session, then briefly. `CLAUDE_HOOK_VERBOSE=1` always prints
  the full text.
