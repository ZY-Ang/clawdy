---
name: new
description: Set up a new small web app repo — asks four questions, points at the best current generator for the chosen stack, then scaffolds what generators skip (CI, security-rules tests, quota and backup alerting, GitHub hygiene). Use when starting a new app, adding hosting or a database to an empty repo, or when asked which stack to build something on.
---

# Start a new app

Point the user at a generator for the app itself, then add what generators skip. Never rebuild what a
generator already does.

## 1. Four questions

Ask with your question tool (`AskUserQuestion` or `ask_question`), one at a time, each with a recommended default. Stop as soon as the answers
decide a stack, and skip any the user already answered.

1. **Who uses it?** just me / family / staff / anyone with the link
2. **Does it need a real server?** a backend, a job queue, Postgres, a local model
3. **Does anything have to run at home?** a local LLM, files on a box you own, a USB device
4. **Is it for the business?** only if question 1 said staff or public

## 2. Pick the stack

First match wins:

| If | Stack | Generator |
| --- | --- | --- |
| question 3 is yes | **E** self-hosted | none |
| question 2 is yes | **D** Railway: container and Postgres | none |
| Postgres, but no long-running server | **C** Supabase | Lovable |
| business and public | **B** Cloudflare | none |
| otherwise | **A** Firebase | Google AI Studio |

**Only the template for A exists.** For the others, say so, and offer the CI and repo setup now.

**Database, auth, storage and server come from one vendor**, so there is one bill and one place to debug.
Static hosting may be elsewhere if it holds no secret. Anything holding a `DATABASE_URL` or service-role
key counts as part of the backend.

## 3. Point at the generator

One line, then stop. This step is optional: an existing app starts at step 4.

The generators were checked in August 2026. Search again if that is over 90 days ago, because they change
terms and get replaced. If one now ships CI, rules tests and backup alerts, recommend it over this kit.

## 4. Add what it skipped

1. **GitHub hygiene:** labels including `needs-human`, a PR template, a `.gitignore` covering `.env` and
   build output, and branch protection where the plan allows it.
2. **CI:** a PR builds a preview, and a merge deploys. Access rules deploy only on merge, because previews
   share the production database.
3. **Security-rules tests:** test every claim the rules make, against the emulator. Generators deploy rules
   without testing them.
4. **Quota and backup alerts:** a free tier can stop without warning, and a single copy of the data can be
   lost.

For stack A (`templates/` is at `../../templates/`, relative to this file):

```bash
node templates/static-firestore/init.mjs --into <dir> --name <name> --project-id <id> --allow <emails>
npm install && npm run check && npm test
```

Then hand over `docs/SETUP.md`. Creating the Firebase project, deploy account and sign-in provider needs a
person with a browser.

## Rules for any stack

- **Auth on every route the network can reach.** Everyone on a private network reaches every route.

## Rules for stack E

- Never expose it publicly. Refuse and explain; public means A to D.
- One database and one role per app, so a migration in one cannot touch another.
- CI runs on a self-hosted runner, with shell steps rather than marketplace actions, which may not work
  there.
- Secrets come from the platform's secret manager as a file. An environment variable is readable by
  anything with access to the container runtime.
- An alerting tool must not run only on the machine it watches, because it cannot report that machine's
  failure.
- Identities, secret files, database roles and hostnames belong to your own platform's repository.

`docs/mvp-kit-plan.md` in the clawdy repository has the reasoning.
