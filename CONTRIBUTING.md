# Contributing

## Adding a plugin

```
plugins/<name>/
  .claude-plugin/plugin.json   name, description, version
  skills/<skill>/SKILL.md      Antigravity does not load a SKILL.md at the plugin root
  bin/  lib/  hooks/  tests/
```

1. Add an entry to `.claude-plugin/marketplace.json` pointing at `./plugins/<name>`.
2. Run `claude plugin validate .`
3. Try it: `claude --plugin-dir ./plugins/<name>`, and `agy plugin install ./plugins/<name>`

- A slash command comes from `user-invocable: true`, not a `commands/` directory.
- Hooks call files through `${CLAUDE_PLUGIN_ROOT}`. Only Claude Code's Bash tool has a plugin's `bin/` on
  `PATH`, so a skill also says where its commands are.
- `agy` converts `hooks/hooks.json` for Antigravity, but not what a hook reads and prints. See
  `plugins/opinionated-claude/lib/antigravity.sh`.
- Do not source files from another plugin, because it may not be installed. Copy the file and say so.

To support another tracker, see [`plugins/pm/lib/PROVIDERS.md`](plugins/pm/lib/PROVIDERS.md).

## Shell

- **POSIX `sh` only**, checked with `dash -n` in CI. Scripts may use `jq`, plus the host's client: `gh`,
  `glab` or `curl`. The mvp-kit template is the exception and uses Node.
- **No apostrophes inside a single-quoted `jq` program.** One ends the program.
- **End an `EXIT` trap with `|| :`.** Otherwise the trap's last command replaces the exit status.
- **Exit `0` yes, `1` no, `2` could not tell.** Never report "could not ask" as "no".
- **Read an exit status without a pipe.** After one, `$?` belongs to the last command.
- **Print the underlying tool's error** under your own message.

## Tests

One file per command in `plugins/<plugin>/tests/`, with fixtures and no network.

- **Test both directions.** A check that always fires passes every positive test.
- **Assert the exact thing**, not something that implies it.
- **Revert each fix and confirm its test fails.**
- **Capture fixtures from a real response.** A hand-written one repeats the code's misunderstanding.
- **In a restricted `PATH`, link every tool the script needs**, and assert that the removed one is gone.
- `plugins/pm/tests/live.test.sh` is the one networked test. It is opt-in, and must not run against GitHub.

## Versions

Every shipped change bumps its plugin's version, or installed users never receive it. CI checks this;
`tests/` is exempt. If another branch merges the same number first, go past it.

## Pull requests

- CI must be green. The `suite` check is required.
- Say what is not proven.
- Agents start everything they post with 🤖, because `check-replies` uses it to tell who spoke last.
- **This repository is public.** Leave out employer names, internal hostnames and product names. GitHub keeps
  earlier revisions, so an edit does not remove them.
