# Working this repository

## Merge authority

Agents have their own access. Merge your own pull request autonomously, when you deem fit, if
the code owner(s) have already approved it on GitHub. No approval, no merge.

## The user's words

- Always quote the user verbatim.
- Never twist the user's words: no stronger, weaker or wider version, and no cuts.
- Words matter. In issues, work items and project trackers, never write acceptance criteria
  or tasks the user has not agreed to.
- Mark your own proposals "proposed" until the user says yes.
- Add no file, place or check the user did not name.
- A screenshot or emoji with no words gets a question, not a guess.

## Claim before you write code

Run `backlog-claim <n>` before the first commit. It opens a draft PR, so review findings become
threads there instead of separate issues.

## Tests

Revert each fix and confirm that its own test fails. A test that only checks for the absence of an
error also passes when the command never ran.

## Checks must fail loudly

A check that never runs looks the same as one that finds nothing. `.github/bin/hooks-executable`
checks that every hook is executable in the git index, because some file systems report every file
as executable.
