# Cost discipline

What this skill keeps out of the main context, why the run count is what it
is, and which steps are delegated. Read it when deciding whether
to delegate a step, before changing a run count, or before picking a
`/code-review` effort.

## Table of Contents

- [Code review effort](#code-review-effort)
  - [Why never `low`: a diff it cannot see](#why-never-low-a-diff-it-cannot-see)
- [What the startup costs](#what-the-startup-costs)
- [Run budget](#run-budget)
- [What is delegated](#what-is-delegated)
  - [Foundational issues: what the backlog builds on](#foundational-issues-what-the-backlog-builds-on)
  - [The floor: too small to delegate](#the-floor-too-small-to-delegate)
- [What parallel mode costs](#what-parallel-mode-costs)

The main context holds the selection and the verdicts, nothing else. Issue
bodies go to the triage agent, diffs stay in the sub-agent run that produced
them, CI logs and verify output reach the parent through a file rather than
through the prompt. If you find yourself about to read a full GitHub API JSON
blob, a workflow log, or an unrelated part of a diff in the main context,
that is the signal to delegate or scope the read instead.

Labeling is the cheap half of this by design: the backfill is a pure script
pass with a one-line summary, and re-deriving priority from issue prose
happens once per issue -- ever -- because the answer is written back to GitHub.
On a labeled backlog the whole ranking step is `--select`, three lines, no
spawn at all. Never re-read bodies to reconstruct a priority a label already
carries; if a label looks wrong, fix the label.

## Code review effort

Only for [step 4](../SKILL.md#4-review-the-branch)'s local pass.

`/code-review <effort> <branch> --fix` forks and runs entirely outside this
session's context -- the finders' reads never reach here, only the findings
do. Effort controls how much of that runs:

**`medium` is this repository's default effort.** The owner set it as the
standing choice for every branch this skill reviews; use it unless the `high`
row below genuinely applies, and never drop to `low` to save time on a diff
that looks small.

| effort | pipeline | when |
|---|---|---|
| `low` | one pass, no verify sub-pass, at most 4 findings, skips test/fixture hunks | **never** in this skill -- see below |
| `medium` | 8 finder angles x 6 candidates, 1-vote verify, at most 8 findings (precision-biased) | **the default** -- every branch, unless the next row applies |
| `high` | same 8 angles, 1-vote verify biased toward recall, at most 10 findings | the change can lose or corrode state that already exists -- a persistence format, a migration of stored user data, a released public contract real consumers are on -- or it rewrites a gate (a test that decides what "green" means, a lint rule, a workflow), or the user asked for one |

Diff size or file count alone is not a reason to escalate -- `medium` already
reads the whole diff for scope and correctness, and a big mechanical rename is
exactly the shape it handles well. Never `ultra`: it runs in the cloud, is
billed per use, and the prompt that defines it says explicitly that a model
cannot launch it itself.

### Why never `low`: a diff it cannot see

`low` **skips test and fixture hunks**. That is wrong whenever a file under
`Tests/` or `scripts/tests/` *is* the gate rather than a consumer of one --
`ArchitectureBoundaryTests`, a harness check, a script test that pins a failure
contract -- and it fails silently: a diff confined to such a file comes back
`(none)` in a few seconds, which reads exactly like a clean review and is not
one. Observed cost: a gate change reviewed at `low` returned no findings;
re-run at `medium` it returned four, all reproduced against the branch, one of
them a security rule that silently accepted three of the four YAML spellings
it existed to reject.

Whatever the effort, ask what the review actually read before accepting a
clean verdict:

- **A clean verdict that names what it skipped is not a clean verdict.** A
  result like "the entire diff is confined to X, which this review level skips"
  is the review telling you it abstained. Read the sentence, not the empty
  findings list.
- A run that escalated to `high` says so in the step 10 report, with the
  reason -- otherwise it looks like drift away from the standing default.

## What the startup costs

Steps 1 through 2c are one `plan.py` call and one `gh` fetch pair -- preflight,
ranking, selection, repo profile and grouping in a single block. Two things keep
it there, and both are easy to undo by accident:

- **The digest cache.** Every `issue_digest.py` call inside the same few minutes
  reads the fetch the plan already paid for; `--issue`, `--detail` and
  `--body-chars` all filter data already in hand rather than re-fetching it.
  What breaks this is asking the same question in three calls -- a `--select`,
  then a `--rank-only`, then a list of `--issue` numbers -- which is what
  `--with-rank` and `--detail-top` exist to collapse. Pass `--refresh` only
  after this run changed the backlog; passing it habitually turns the cache off.
- **The reference files.** `dependency-triage.md` and `worktree-parallelism.md`
  are ~380 lines between them and are *not* hot-path reading any more. The plan
  answers what they used to be read for; open them when it says `PARTIAL`, when
  a gate fails, or before cleanup -- not on every run.

The one thing worth spending on at startup is `issue_digest.py --detail-top K`
when the picked issues' bodies genuinely have to be read. That is still one
call, and it is bounded by K.

## Run budget

Run count scales with issue count, not with thoroughness: one triage spawn
(optional), one implementation sub-agent per issue plus up to 2 resume/patch
runs when this session's judgment finds the first incomplete, one
`/code-review` per branch, in parallel mode one fix sub-agent per branch that
had accepted findings (none when a review came back clean), one repair
sub-agent per failing CI attempt (capped at 3). This session's own
judgment calls -- reading the implementation diff, reading `--fix`'s diff,
deciding what CI failure means -- cost targeted reads in this context, never a
spawn. Filing a follow-up (step 8) never adds a run either: whatever found it
already returned the lead under `FOLLOW-UPS`, and confirming it costs a
couple of targeted reads.

Two things scale that count beyond the issue list itself, both deliberately
bounded:

- **Background design agents (step 8b)** -- one run per design-blocked
  issue, capped at 3 in flight. They cost nothing in wall-clock on the shipping
  path (nothing ever waits on one) and almost nothing in this context: what
  comes back is a verdict and a two-line approach, while the design itself goes
  to the issue. What they buy is a backlog that stops accumulating undecided
  work -- the single most expensive thing a backlog can hold, because every
  future ranking pass re-reads it and skips it again.
- **Shipping the run's own follow-ups (step 8c)** -- a full steps 3-8 cycle per
  follow-up, the same cost as any issue. This is why depth is capped at 1: a
  run that shipped what it filed, and then what *that* filed, has no
  termination condition and no budget the user agreed to. Depth 1, then stop
  and report.

## What is delegated

Work is not split by model. Every spawn is a general-purpose sub-agent that inherits
this session's model and effort (`AGENTS.md`'s "Sub-agents"); a spawn buys context
isolation, parallelism, or an independent reading, never a cheaper or stronger model.

| Step | Why it is a sub-agent |
|---|---|
| 2 priority research | reads the bodies of a whole backlog; only the pick comes back |
| 3 implementation (and its resumes) | the exploration and the diff stay out of this context |
| 4 review fix (parallel mode) | it writes in each branch's own worktree, several at once |
| 4 review fallback | the reader must not be the session that judged the change |
| 6 CI repair | the log and the hunt for the cause stay out of this context; a fresh agent takes the third attempt, because two failures mean the first one's reading is wrong |
| 8b design decision | it runs in the background while this session ships |

A resume or patch run goes to the same agent by `SendMessage` while it is reachable
([implement-and-review.md](implement-and-review.md#resuming-a-run)). The design
agent is also the only sub-agent here that writes to GitHub (one comment, one
label) and the only one that writes no code at all.

### Foundational issues: what the backlog builds on

Some issues are not "fully specified work with a clear pass/fail" even when
their body is excellent, because what they produce is a **shape other issues
copy** rather than a behavior a test pins down. Say so in the implementation prompt,
and judge the returned shape itself, not only its acceptance lines, when the issue is
any of:

- **Architecture or a skeleton** -- a new target in `Package.swift`, the
  composition root in `App/`, the Core / UI / Platform boundary, the app shape
  (device family, scene model).
- **An interface, port, or schema** -- a new Core port and its adapter, an error
  taxonomy, a persisted data shape. The first implementer fixes the vocabulary
  every later one inherits.
- **A skill, instruction file, or gate design** -- a `SKILL.md`, `AGENTS.md`, a
  SwiftLint custom rule, a harness check, a CI job that defines what "green"
  means. These are prompts and policies: they are read by every future run, and
  a mediocre one degrades work long after this run ends.

The test is not difficulty, it is **blast radius**: would a wrong call here be
cheap to correct in its own follow-up, or would it be copied by every issue
after it? Only the second is foundational.

Signals visible before spawning, straight off `issue_digest.py`: an
`unblocks=N` of 2 or more, a `foundation`/`schema`/`interface` signal, or a
Done-means written as a structure to establish rather than a behavior to
observe. Any one of those is a reason to look; the blast-radius test decides.

Everything else is not, which is most of a backlog: bug fixes,
removals, mechanical rewrites, config edits, documentation that follows a shape
already settled, and any issue whose Done-means is a command that passes. A
removal-only issue is not foundational even when it is `P0` and unblocks the whole
chain -- deleting what a decision already condemned carries no design in it.

Implementation stays delegated even when the main session could do the work
itself -- a deliberate exception to "do it yourself", bought for context
isolation: the diff and the repository exploration are never needed in the main
context again once this session has judged the result.

### The floor: too small to delegate

That exception buys context isolation, and an issue with almost no context to
isolate does not repay it. Below a certain size the handoff costs more than the
work: writing a self-contained prompt, waiting, reading the report, then
re-deriving enough of the diff to judge it -- for a change this session could
have made and verified in a couple of commands.

Implement it directly when **all** of these hold:

- the whole change is a handful of lines in one or two files, and this session
  already knows which lines from the issue body or a finding it just read;
- there is no exploration to do -- nothing to search for, no unfamiliar module
  to learn;
- the verification is a command whose output this session reads anyway
  (`just test-fast TodoItemTests`, `just lint`, the gate);
- it is not foundational by the test above. A three-line change to an interface
  or a gate is still foundational -- size is not the same question as blast
  radius, and this floor never overrides that section.

A dependency pin closing a named advisory, a one-line config fix a review
turned up, a stale reference in an instruction file: these are the shape. Say
in the step 10 report that the run implemented it directly, so the choice is
visible rather than looking like a skipped step.

Everything above that floor -- anything with a file to find, a module to read,
or a test to design -- stays delegated.

## What parallel mode costs

Parallel mode does not reduce the number of runs -- the same issues need the
same implementations. What it changes is when they happen, and what has to be
set up first.

**Added, per issue in a parallel batch:** one dependency install and one
baseline verify (`worktree_setup.sh`), both outside this context -- the parent
reads one `verdict:` line each. Plus, per branch with accepted review
findings, one fix run that serial mode gets for free from
`/code-review --fix`.

**Saved:** the implementations overlap instead of queueing, which is the
longest stretch of a run, and nothing in this context grows to pay for it --
each sub-agent's exploration and diff still stay inside its own run.

The break-even is group size. One issue in a group means paying the setup for
no overlap at all, which is why the plan refuses to parallelize a group smaller
than 2. The default cap of 3 comes from somewhere else entirely -- rebase churn
as the default branch moves under the batch -- not from cost, which is why
`plan.py --max-parallel` can raise it when the user asks for more and why
nothing else should. Every issue past 3 in a batch is another branch that has to
be brought forward after each merge in the batch, and that churn grows with the
square of the group, not with it.

A repo that fails the viability gate costs one worktree's setup to discover,
once per run. The answer is a property of the repository, not of any issue:
never re-test it per issue.
