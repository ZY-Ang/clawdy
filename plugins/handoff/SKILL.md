---
name: handoff
description: Write a handoff document that lets a fresh session resume work without re-discovering context. Use when the user runs /handoff, asks to "wrap up", "hand off", "save context" or "pass to a new session", says the context window is getting full or auto-compact is about to fire, and at the end of a long debugging or implementation session.
---

# Handoff

Write one file a new session can read in 30 seconds and continue from.

**Path:** `$CLAUDE_HANDOFF_DIR/handoff-<session>-<description>-<time>.md`, with
`~/.claude/handoffs/` as the default directory.

- `<session>`: the argument the user passed; leave it out if there is none.
- `<description>`: 2 to 4 words in kebab-case that name the goal.
- `<time>`: from `date +%Y-%m-%d-%H%M`. Never invent it.

## Sections, in this order

```markdown
# Goal
The underlying objective, in one or two sentences.

## Current state
What works, what is half-built, and the last test result.

## Files in flight
Files with unfinished edits, one line each.

## Changed
Finished edits the next session inherits, one line each.

## Failed attempts
What was tried, and why it failed.

## Next step
One concrete action.
```

- **Do not ask the user for the content.** Take it from the session, `git status`, `git diff --stat` and
  `git log`.
- **"Failed attempts" matters most**, because nothing else in the repo records it. Read the conversation
  for reverted edits and abandoned approaches.
- **No empty section.** Write "None this session", so a gap does not look like an oversight.
- Leave out what a new session finds by itself, such as the language or project layout.
- Use repo-relative paths in backticks.

## Afterwards

Print the path, the goal, the next step, and a prompt to paste:
"Read `<path>` and continue from Next step."

Do not commit the file; it is scratch state. Do not run `git stash`: the next session needs the
uncommitted changes.
