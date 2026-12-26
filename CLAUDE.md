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

`backlog-claim <n>` **before** the first commit, not after the work is done. It opens a
draft pull request immediately, and that is the point rather than a formality: with a PR
open from the first commit, a review finding becomes a thread GitHub tracks and resolves.
With no PR it has nowhere to live but a new top-level issue, competing with real work for
queue position.

That is not hypothetical here. Five open issues in this repo — 25, 27, 28, 29 and 30 — are
findings against branches that were in flight at the time. Every one should have been a
review thread.

## Tests assert what happened, not that nothing went wrong

A test that greps for the absence of an error passes when the binary dies with empty output,
and passes when the fix it guards is reverted. Four tests written in this repo failed exactly
that way, and each was found by mutation rather than by reading:

- one matched the hook's own help text, so it passed whatever the code reported
- one asserted an exit code that was identical with and without the fix
- one checked for "could not parse" against a binary that says "could not scan"
- one was silenced by a *later* fix, which stopped the failure being an error at all

**So mutation-test every fix: revert it and confirm the suite fails at exactly the test that
names it.** A fix with no failing mutation is a fix with no test, whatever the assertion says.

## A guard that never runs looks exactly like a guard with nothing to catch

Two hooks shipped non-executable and had never run once since release. Six test suites
refused to execute on any machine with `gh` installed, hiding 203 assertions and a call to a
function that does not exist. In all three cases the code looked present and the plugin
looked healthy.

Prefer checks that fail loudly on absence: `.github/bin/hooks-executable` asserts every hook
named in a `hooks.json` is executable **in the git index**, because a filesystem that reports
everything `0777` — a network share, a mounted volume — hides the committed mode entirely.
