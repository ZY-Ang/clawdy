---
name: statusline
description: Set up or adjust the Claude Code statusline — model, context percentage, token counts, and cost on Bedrock and DeepSeek, where you are billed per token. Use when the user wants a statusline, asks why cost is or isn't showing, wants a different currency, or runs /statusline.
user-invocable: true
---

# Statusline

This works in Claude Code only.

```
[Opus 4.5] 42% context | in:120.4k out:8.1k
[deepseek-v4-pro[1m]] 42% context | in:1.0M out:1.0M | total: $2.64 | turn: +$0.66
```

Cost shows only where you are billed per token. On a claude.ai subscription the figure would be an
estimate nobody charges you.

## Install

```bash
"$HOME/.claude/plugins/marketplaces/clawdy/plugins/statusline/bin/claude-statusline-install"
```

Start a new session to see it. It needs `jq`.

- It copies the script to `~/.claude/statusline.sh` and points `statusLine` at it. Claude Code runs the
  statusline without the plugin's `PATH`, so a bare command name does not resolve.
- `--project` writes the repo's `.claude/settings.json` instead.
- It never replaces a different `statusLine` you already set.

## Settings

| Variable | Default | What it does |
| --- | --- | --- |
| `CLAUDE_STATUSLINE_COST` | `auto` | `auto` (Bedrock and DeepSeek), `always` or `never` |
| `CLAUDE_STATUSLINE_CURRENCY` | `$` | symbol to print |
| `CLAUDE_STATUSLINE_FX_RATE` | `1` | multiplies the USD figure; you update it, nothing fetches a rate |
| `CLAUDE_STATUSLINE_DEEPSEEK_RATE` | `auto` | `auto` (from the clock), `peak` or `offpeak` |

## When cost shows

- the model id or display name starts with `bedrock`, or `CLAUDE_CODE_USE_BEDROCK` is `1` or `true`
- the model id starts with `deepseek-v4-pro` or `deepseek-v4-flash`

Any other id shows no cost, because a made-up number is worse than none.

## DeepSeek prices in the script

USD per 1M tokens, off-peak, from the
[rate card](https://api-docs.deepseek.com/quick_start/pricing) effective 2026-08-16:

| Model | Input (cache miss) | Output |
| --- | --- | --- |
| `deepseek-v4-flash`, `deepseek-v4-flash-vision-exp` | $0.22 | $0.66 |
| `deepseek-v4-pro` | $0.66 | $1.98 |

Peak is twice that: 09:00–12:00 and 14:00–18:00 Beijing time, weekdays only. The total is an upper
bound, because the session data does not separate cached input.

## Troubleshooting

- **Nothing appears:** the command does not resolve, and a failing statusline prints nothing. Test it,
  then re-run the installer if it fails:
  ```bash
  echo '{}' | "$(jq -r '.statusLine.command' ~/.claude/settings.json)"
  ```
- **An update did not take effect:** refresh the marketplace and re-run the installer, because the script
  is a copy.
- **`turn:` stays at 0:** it moves only when you send a message.
- **`turn:` jumps or goes negative:** the DeepSeek rate changed between peak and off-peak, or the session was
  reset. It is not a billing error.
