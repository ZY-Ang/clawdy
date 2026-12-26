# mvp-kit plan

Facts here were checked in August 2026. Check prices, limits and terms again before relying on them.

## Why it exists

Google AI Studio (Firebase) and Lovable (Supabase) already create the database, auth, rules and deploy.
Rebuilding that would duplicate them. None of them does this:

1. GitHub hygiene: labels, `.gitignore`, branch protection
2. CI: tests, and preview kept separate from live
3. Security-rules tests: AI Studio deploys rules it drafted, and Google tells you to double-check them
4. Backup and quota alerts

So the kit points at a generator, then adds these four. If a generator starts doing them, recommend it and
retire the kit.

## One vendor for the stateful plane

Database, auth, storage and server come from one vendor. Splitting them means two bills, two sets of
credentials, two status pages and extra latency. $5 a month on one vendor beats free across two.

Static hosting may be elsewhere if all of these hold:

- it serves files only
- it holds no secret the browser does not already see
- losing it loses no data

A function or container holding a database credential fails this, so Cloud Run with Neon is out and a static
site with Supabase is fine.

## Stacks

| | Everything from | Cost | Picked when | Catch |
| --- | --- | --- | --- | --- |
| **A** Firebase | Hosting, Firestore, Auth | $0 | known users, low traffic (default) | 10 GB/month transfer, then the site is off until next month |
| **B** Cloudflare | Workers, D1, R2, Access | ~$5/mo | business and public | the free tier stops at daily limits shared by the whole account |
| **C** Supabase | Postgres, Auth, Storage, Functions | $0 | Postgres, no long-running server | pauses after 7 idle days |
| **D** Railway | container, Postgres | ~$5–7/mo | a server or container must keep running | not free |
| **E** self-hosted | your own box | $0 | something must run at home | internal only |

Also known:

- Vercel Hobby does not allow commercial use.
- Firebase Blaze has no spend cap by default, so set a budget alert.
- Firebase Storage needs Blaze since February 2026.
- GitHub gives private repos 2,000 Actions minutes a month.

Anything outside these five needs fresh research: price, limits, commercial terms, sources with dates, the
catch, and one recommendation that keeps the stateful plane on one vendor.

## Stack E

The kit covers the app. The platform around it is specific to one installation and belongs in that
platform's own repository.

- CI targets a self-hosted runner, with shell steps.
- Secrets arrive as a file from the platform's secret manager.
- One database and one role per app.
- Memory limits stay in the compose file, so one app cannot take the box down.
- Back up with `pg_dump` to another machine. RAID survives a dead disk, not a deletion.
- Alert from another machine too, and alert when data stops arriving.

## Every stack gets

- an app skeleton
- a preview on each PR, and a deploy on merge
- access rules deployed from the repo on merge, never by hand or from a PR
- `AGENTS.md`, `.gitignore` and labels

## Build order

1. **A** — built; still to be deployed once by hand
2. `/mvp-kit:new` — built
3. A research agent that re-checks facts older than 90 days — not built
4. **C**, then **D**, **E**, **B** — not built
5. `/mvp-kit:audit`: report PASS or MISSING for an existing repo, flag a split stateful plane, open a PR, and
   never overwrite a file that differs — not built

## Checks

- `/mvp-kit:new` in an empty repo gives green CI, a preview on the PR and a live URL after merge.
- An allow-listed Google account signs in; any other is refused.
- No generated stack splits the stateful plane, even when asked for the cheapest option.
- Old facts are checked again, with a source and date for each.
- Stack E refuses a public URL, and refuses to host the alerting tool that watches it.
- `/mvp-kit:audit` run twice on a generated repo passes twice and opens no PR.

## Lessons to keep

- Test the built files. A minifier can change behaviour.
- Enforce access on the server. Users can edit the page's JavaScript.
- Require `email_verified` and keep one sign-in provider, or strangers can register themselves.
- Guard against an old client overwriting newer data.
- Set cache headers, so users do not keep an old build.
- Check that the docs do not ask for a step CI already does.
