# clawdy

Plugins for Claude Code and Antigravity. Small, opinionated tools that do one job.

```
/plugin marketplace add ZY-Ang/clawdy
/plugin install pm@clawdy
```

| Plugin | What it does |
| --- | --- |
| [**adhd**](plugins/adhd) | Shapes every reply for a reader who takes in only the first five or six words. |
| [**devloop**](plugins/devloop) | Works pull requests unattended: proves a PR is ready before asking for review, and replies only after pushing the fix. |
| [**handoff**](plugins/handoff) | Writes a document a fresh session can resume from, including what already failed. |
| [**mvp-kit**](plugins/mvp-kit) | Adds CI, security-rules tests and backups to an app an AI generator built. Early; one stack works. |
| [**north-star**](plugins/north-star) | Agrees a goal with you, then works towards it unattended until it is provably reached. |
| [**opinionated-claude**](plugins/opinionated-claude) | Installs working conventions into your `CLAUDE.md` or `AGENTS.md`, with hooks that enforce them. |
| [**pm**](plugins/pm) | Files issues, asks you questions without blocking, and orders the backlog. Works with GitHub, GitLab and Gitea. |
| [**statusline**](plugins/statusline) | Shows model, context and tokens under the prompt, with cost on Bedrock and DeepSeek. |

`issues` is deprecated; its commands moved into `pm`.

## Antigravity

```
git clone https://github.com/ZY-Ang/clawdy
agy plugin import ./clawdy/plugins/pm
```

To update, run `git pull` in the clone, then the import again with `--force`. The skills and commands work. The
hooks and `statusline` work in Claude Code only.

## Updating Claude Code

In a session:

```
/plugin marketplace update clawdy
/reload-plugins
```

From a terminal, then restart Claude Code:

```
claude plugin marketplace update clawdy
claude plugin update pm@clawdy
```

Both commands are needed: the first refreshes the catalog, the second moves your install. The `@clawdy`
suffix is required.

## Contributing

See [`CONTRIBUTING.md`](CONTRIBUTING.md).
