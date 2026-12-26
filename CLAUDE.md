# Working this repository

## Merge authority

The user's words, quoted verbatim:

> FYI your github credentials have been changed - an agent can no longer merge their own PRs WITHOUT an APPROVAL from the relevant code owners. So that rule is no longer accurate.
>
> It should now roughly be: agents have their own access, and are to automatically merge when they deem fit autonomously. If the code owner(s) already stamped an approval on the PR

A later message from the user, quoted verbatim:

> the github guardrails will prevent accidental merges in other conditions, as per normal review flows

Agent's notes (not agreed): the user wrote "roughly", so the wording above is theirs and
the rest of this section is not yet rewritten to match. Read the old rule below as
superseded by those words. This repository has no `CODEOWNERS` file, so who counts as "the
relevant code owners" is not written down.

### Superseded rule, kept for history

**A human reviews everything. An agent does not merge its own pull requests.**

Recorded from https://github.com/ZY-Ang/clawdy/issues/34, where the answer was:

> Human reviews everything by default. Only in extreme situations should a bot auto-merge
> its own PRs.

So the agent's job ends at **READY FOR REVIEW** or **READY TO MERGE**, proved with
`pr-watch`, and the next issue starts. Waiting for a merge is not a reason to idle.

"Extreme situations" is deliberately not enumerated here. If a case seems to qualify, it is
a case for asking, and asking costs one round trip against a merge nobody sanctioned.

This is written down because it is otherwise re-inferred every session — and the signals
mislead. A pre-push hook guards `git push`, not `gh pr merge`; on GitHub Free, rulesets are
not enforced on private repositories, so the absence of a block proves nothing; and a human
merging a PR themselves reads as policy or convenience with equal plausibility.

## The user's words

The user's instruction, quoted verbatim:

> 1. to always quote the owner verbatim
> 2. never twist the owner's words
> 3. words fucking matter. Do not use twisted versions of words in issues, work items, or project trackers to denote acceptance criteria or tasks that the user has not agreed upon.

Example, from the user's screenshot. The user wrote "should be able to". The agent
recorded "must" in an issue comment, and had to reduce the comment to the user's exact
words.

### How to follow it

Written by the agent. These are not the user's words, and the user has not agreed to this
wording yet.

1. **Quote, never restate.** Every line credited to the user is a blockquote copied
   character for character from their message: same case, same punctuation, profanity kept.
   No `[...]`, no cut words, no two messages joined. If it is too long to quote whole, link
   the message instead.
2. **The same words stay the same words.** Do not swap one word for a stronger or weaker one.
   "should be able to" is not "must".
3. **Two places, never mixed.** The user's words go under a heading that holds quotes and
   nothing else. Headings such as "Set by the user", "Acceptance criteria" and "Done when"
   hold the user's quote only. Anything the agent adds goes under "Agent's notes (not
   agreed)".
4. **A proposal stays a proposal.** Leave it unchecked and marked "proposed" until the user
   says yes, then quote the yes beside it. Never write "Status: accepted" on an agent's own
   recommendation. For merging, follow "Merge authority". If the agent's content disagrees
   with a user quote, the quote wins and the agent asks.
5. **A remark keeps its context.** Quote it with what it was about. Never write it as a
   wider rule.
6. **Only the places the user named.** Do not add a file, a place or a check the user did
   not name.
7. **No words from the user, no words in their voice.** A screenshot, a circled cell or an
   emoji gets a question, not a guess.
8. **Check before filing.** Find each line credited to the user in the user's message. If
   it is not there exactly, delete it or move it to "Agent's notes (not agreed)".
9. **When the user says a line is wrong,** replace it with their exact words. Do not
   rephrase it and file it again.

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
