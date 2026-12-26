# mvp-kit

AI generators build the app. This puts it under CI, tests the security rules they wrote, and sets up
backups.

```
/plugin marketplace add ZY-Ang/clawdy
/plugin install mvp-kit@clawdy
```

Then run `/mvp-kit:new` in the folder for your app. It asks four short questions, points you at the fastest
way to build the app, and adds what that tool skips:

| | What it sets up |
| --- | --- |
| **CI** | pull requests build a preview; merging deploys the live site |
| **Security-rules tests** | 12 tests that fail the build if your "only these people can get in" rules stop working |
| **Backups** | a second copy of your data |
| **Repo setup** | issue labels, a PR template, a `.gitignore` |

Google AI Studio deploys the security rules it writes, and nothing tests them. If they are wrong, anyone
with your URL can read or delete everything.

An app you already have skips straight to the second half.

## Status

| | State |
| --- | --- |
| Firebase: Hosting, Firestore, Google sign-in | works offline against the emulator; never deployed to a real project |
| Supabase, Railway, self-hosted, Cloudflare | not built |
| `/mvp-kit:audit`, for a repo you already have | not built |

The template is in `templates/static-firestore/`; `init.mjs` writes it into a new folder. The reasoning is in
[`docs/mvp-kit-plan.md`](../../docs/mvp-kit-plan.md).
