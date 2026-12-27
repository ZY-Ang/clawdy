---
name: issues
description: Deprecated. This plugin's commands moved into `pm`. Install `pm` and uninstall this.
user-invocable: true
---

# issues — moved into `pm`

```bash
claude plugin install pm@clawdy
claude plugin uninstall issues
```

Updating `issues` is not enough, because the commands no longer ship here. In `pm` they keep the same
names and flags, and `/issues:issues` is now `/pm:tracker`.

This plugin ships no forwarding commands. Two copies of `file-issue` on `PATH` would let install order
decide which one runs.
