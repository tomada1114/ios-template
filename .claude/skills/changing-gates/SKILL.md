---
name: changing-gates
description: >
  Covers editing a file that enforces rather than implements: .swiftlint.yml,
  .swiftformat, Package.swift's strictSettings, mise.toml, .githooks/pre-commit,
  scripts/lint.sh, scripts/coverage.sh, the scripts/guard/ commit-time guard, a
  scripts/checks/ harness check, or a .github/workflows/*.yml workflow. Use when a
  SwiftLint rule is added, disabled, or loosened, a SwiftFormat option changes, a target
  is added to Package.swift, a tool pin is added or bumped, a pre-commit section, a
  harness check, or a CI job or step is proposed, the coverage floor is touched, or the
  question is which gate would have caught a change - including what none of them sees.
---

# Changing Gates

**Owns:** a change to a file that enforces rather than implements — `.swiftlint.yml`,
`.swiftformat`, `Package.swift`'s `strictSettings`, `mise.toml`, `.githooks/pre-commit`,
`scripts/lint.sh`, `scripts/coverage.sh`, the commit-time guard under `scripts/guard/`,
the harness checks under `scripts/checks/`, and `.github/workflows/*.yml` — and which
gate can see a given change at all, recorded in
[references/enforcement-layers.md](references/enforcement-layers.md). **Does not own:**
adding a package dependency (the Dependency Policy in the `configuring-the-project`
skill); the content of a repository-specific lint rule; how a script under `scripts/` is
written (the `writing-repo-scripts` skill); the label set in `.github/labels.yml`
(`triaging-issues`).

Never weaken a gate to make a check pass: that rule is stated in `AGENTS.md`'s
"Security and human approval" and "Important Reminders" sections, and this skill does
not restate or relax it. A change that lowers, disables, or widens a gate needs a
human's sign-off, and its PR says why the removed protection no longer applies.

## The one rule every gate change shares

A gate file may narrow _what_ a shared script looks at; it never defines a rule of its
own. `scripts/lint.sh` is the single lint script: `just lint`
(`mise exec -- scripts/lint.sh`), the pre-commit hook (`--staged-tree`), and CI's `lint`
job all call it. A new check is therefore added to `scripts/lint.sh`, never inlined as a
command into `justfile`, `.githooks/pre-commit`, or a workflow `run:` step. The same
shape holds elsewhere: CI's `test` job calls `scripts/coverage.sh` (what `just test`
runs) and nothing else, and its `lint` job calls `scripts/tests/run.sh` and
`scripts/checks/run-all.sh` (what `just test-scripts` and `just check-harness` run).
The simulator recipes run only locally. `just check` runs `uitest-build` and
`uitest-run` when `scripts/simulator-relevant.sh --check uitest` says the change touches
the UI or app paths, and `test-ios` when `--check test-ios` says it touches the
platform-adapter paths; without `--check` the same script decides whether CI's `test`
job has macOS work. `just check` runs the launch UI test on an iPhone only. `uitest-ipad`,
`smoke`, `build-device`, and `analyze` run in neither `just check` nor CI:
`just check-release` runs them, after `CHECK_ALL=1 SIMULATOR_FAMILY=iphone just check`
(its iPhone legs pin the family, so a `SIMULATOR_DEVICE` naming an iPad fails them), on
`main` before a release tag and after a batch of merges. `uitest-ipad`
(`scripts/uitest-ipad.sh`) first runs `xcodegen generate` and reads the resolved
`TARGETED_DEVICE_FAMILY` of the app the launch UI test runs in (`xcodebuild
-showBuildSettings`, under the lock): exactly `"1"` skips with a one-line notice, a value
it cannot read fails the run, never skips it. Otherwise it runs `uitest-build` and
`uitest-run` under `SIMULATOR_FAMILY=ipad` on an iPad `scripts/simulator-destination.sh`
resolves at run time (`SIMULATOR_IPAD_DEVICE` picks one; `SIMULATOR_DEVICE` is ignored),
into `build/LaunchUITests-ipad.xcresult`, and shuts that iPad down after only if this
run booted it; why they wait for it, and what that leaves
unseen, is [references/enforcement-layers.md](references/enforcement-layers.md) › Gaps.
`scripts/checks/just-check-matches-ci.sh` holds `just check` and CI to the same set of
gates, in both directions, apart from its reasoned exception list.

A check in `scripts/lint.sh` is three edits, not one:

- the `run …` line, so the check runs and a failure is collected without stopping the
  checks after it;
- the tool in `REQUIRED_TOOLS` for its mode, so a missing tool fails as
  `ERR_LINT_TOOL_MISSING` instead of as a confusing linter error;
- the tool in `mise.toml` and in the `install_args` of ci.yml's `lint` job. That job
  runs on Ubuntu — pinned to `ubuntu-24.04`, because SwiftLint's Linux binary needs the
  `libxml2.so.2` that 26.04 dropped; the comment on its `runs-on:` says when the pin can
  go — and installs only the Linux-capable subset, so a macOS-only tool cannot join
  `scripts/lint.sh` at all — it belongs in a macOS job.

`scripts/tests/run.sh` (`just test-scripts`) is a gate on the gates:
`scripts/tests/lint_test.sh` pins `scripts/lint.sh`, one test file pins each hook
section, and `scripts/tests/checks_test.sh` pins every harness check. A change to one of
those files keeps its test green, and a new script gets a test as
the `writing-repo-scripts` skill › Tests requires.

## `.swiftlint.yml`

`strict: true` makes every warning an error, and `opt_in_rules: [all]` enables every
opt-in rule, so a new SwiftLint release can add rules that fire on a pin bump. Every
entry in `disabled_rules` carries a one-line trailing reason; a new entry without one
is incomplete, and removing a rule needs explicit approval
(the `configuring-the-project` skill). Prefer an inline `// swiftlint:disable:next
<rule>` with a reason when only one site needs the exception — a global disable widens
the gate for every future file; either, used to make a failing check pass, still needs
sign-off. Repository-specific rules live under `custom_rules:`; there are two.

`no_ui_import_in_core` keeps `MyAppCore` from importing a UI, persistence, or
OS-integration framework, and its module list changes together with
`ArchitectureBoundaryTests`' `forbiddenModules` in one commit
(`scripts/checks/core-ban-lists-agree.sh` fails while they differ);
`no_print_in_sources` rejects `print(`, `debugPrint(`, and `NSLog(` in shipped sources.
**REQUIRED:** before editing either rule, read
[references/swiftlint-custom-rules.md](references/swiftlint-custom-rules.md): the
module list and why `os`/`OSLog` stay off it, the boundaries held by the test alone, and
the four load-bearing parts of `no_print_in_sources` a widening edit usually breaks.

`analyzer_rules` holds `unused_declaration` and `unused_import`. They run only under
`swiftlint analyze`, never `swiftlint lint`, so `just lint`, the hook, and CI's `lint`
job never see them: `just analyze` (`scripts/analyze.sh`, in `just check-release`)
does. It makes its own compiler log — a
clean `build-for-testing` of the app scheme and of the package's `…-Package` scheme for
the iOS Simulator — because the analyzer needs every file's compile command, an
incremental build leaves up-to-date files out, and `unused_declaration` counts a
reference only from a file it analyzes: without the test targets an `internal` reached
only through `@testable import` reads as unused, and without the iOS compile so does
code reached only behind `#if os(iOS)`. SwiftLint skips a file it has no compiler
arguments for silently, so the script fails (`ERR_ANALYZE_FILE_NOT_COMPILED`) when any
Swift file under `App/`, `LaunchUITests/`, or a package's `Sources/` or `Tests/` is in
no compile command. `public` declarations are skipped (the rule's default): they are
the package's API. A flagged declaration or import is removed in the code, by hand —
an import can be needed on macOS, which the iOS analysis does not compile, so `just
test` follows — never excluded or disabled; that would be weakening the gate. The
analysis sees only one Debug iOS Simulator compile, so a declaration or import used
only under `#if os(macOS)`, `#if !DEBUG`, or `#if !targetEnvironment(simulator)` is
inactive there and can be flagged falsely: do not delete that one — restructure it so
the analyzed build references it, or report it in the pull request. Every local package
under `Packages/` with a `Package.swift` is built and analyzed, and a checkout path
holding a space is refused (`ERR_ANALYZE_PATH_HAS_SPACE`): SwiftLint splits a compile
command on spaces.
No pull request runs `just analyze`, so an `analyzer_rules` edit is checked by running
it by hand before the pull request. `trailing_comma` is set to agree with
SwiftFormat; the two tools must never disagree about one file.

## `.swiftformat`

`just fmt` applies it (`swiftformat .`); `scripts/lint.sh` only checks
(`swiftformat --lint`), so a formatting change surfaces in `just lint`, the hook, and
CI, never as a silent rewrite. Changing an option reformats the whole tree: land the
option and the resulting reformat in the same commit, and check that the output still
passes `swiftlint --strict`. `--swiftversion` follows the package's tools version.

`--decimalgrouping 3,4` and SwiftLint's `number_separator` must agree, as must
`trailing_comma`; fix a drift by aligning SwiftFormat, never by relaxing SwiftLint. Read
[references/swiftformat-agreement.md](references/swiftformat-agreement.md) for why and
for the `scripts/tests/lint_test.sh` case that fails if the pinned tools drift.

## `Package.swift`'s `strictSettings`

`strictSettings` holds `.swiftLanguageMode(.v6)` and `.treatAllWarnings(as: .error)`
(why, with XcodeGen, the iOS 27 floor, and Just: **BACKGROUND:**
[references/design-reasons.md](references/design-reasons.md)). It is not inherited: each
target passes `swiftSettings: strictSettings` itself, so a new target — source, test, or
a test-support library — must opt in, or it compiles without Swift 6 data-race errors
and with warnings allowed. Removing an entry, or adding an `unsafeFlags` or a per-target
exception, is weakening a gate; a new target is a design change too.

## `mise.toml`

It pins every CLI tool the gates call; scripts call those tools by bare name and the
caller provides PATH. A pin is an exact version, never `latest`, and is not bumped by
hand: it is bumped by Renovate (`.github/renovate.json`), which opens a `deps:` pull
request after a 7-day cooldown. The `configuring-the-project` skill's Toolchain Pinning
is the one statement of that policy, including why `.xcode-version` is the exception
that is hand-bumped; landing the bot's pull requests is the `merging-dependency-prs`
skill. A SwiftLint or SwiftFormat bump is a gate change in its own right: new rules or
formatting may fire, and the fix is to the code or a reasoned `disabled_rules` entry on
that PR, never to skip the bump silently. The Xcode pin lives in `.xcode-version`, which
every macOS job reads through `.github/actions/select-xcode`.

## `scripts/coverage.sh`

It gates line and function coverage of `Sources/MyAppCore/` only, filtered by path, so
`MyAppUI` and `MyAppPlatform` tests add nothing to the floor. The floors are
`readonly COVERAGE_FLOOR=80` (lines) and `FUNCTION_COVERAGE_FLOOR=75` in the script and
nothing else — no environment variable or flag moves either, so every change is a
reviewed diff of this file, and only ever a raise. The script rejects its removed
environment override with `ERR_COVERAGE_OVERRIDE_REMOVED` (`scripts/tests/coverage_test.sh`
holds that). Adding a new way to set the floor from a recipe, workflow, or hook is
lowering it by another route. Read [references/coverage-floor.md](references/coverage-floor.md)
for why only Core is gated and why the function floor sits lower.

## `.githooks/pre-commit`

Independent sections — "Swift lint" and "Staged guard" — each scoped by
the staged paths it cares about, none exiting early, each calling a shared script on the
staged content rather than the worktree. The hook stays lint-only by decision: it never
formats and re-stages, compiles, or runs tests. It only reaches clones that ran
`just install`, a gap `scripts/verify-hooks.sh` narrows but does not close.
**REQUIRED:** before adding or changing a section, read
[references/pre-commit-hook.md](references/pre-commit-hook.md): what each section runs,
the layout and cleanup rules a new section follows, why the hook never builds, and what
`scripts/verify-hooks.sh` does and does not catch.

## `scripts/guard/`

`scripts/check-staged.sh` (the hook's "Staged guard" section) classifies each staged
path with `scripts/guard/paths.sh` first, and only scans the staged blob of a path that
passes with `scripts/guard/credentials.sh`. Staged deletions are never inspected: they
cannot add a secret, and blocking one would block the commit that removes a secret.
Those two files are the list — read them for exactly what is checked.

**REQUIRED:** before adding, removing, or loosening a path or content rule, read
[references/guard-patterns.md](references/guard-patterns.md): what is blocked by path,
what by content, what is deliberately not blocked, and how a new pattern's test fixture
is built.

Removing a pattern or a path rule is weakening a gate. `git commit --no-verify` skips
this guard with every other hook section, and no CI job reruns it: that gap is written
down in [references/enforcement-layers.md](references/enforcement-layers.md) › Gaps.

## `scripts/checks/`

`scripts/checks/run-all.sh` (`just check-harness`) runs every check in the directory,
each re-asserting one claim the harness makes about itself;
[references/enforcement-layers.md](references/enforcement-layers.md) › What
`just check-harness` holds is the full list, and each check's header states what it
reads and what it cannot see. A new check takes `--root DIR` through
`scripts/checks/lib.sh`, gets its failure-mode fixtures in
`scripts/tests/checks_test.sh`, and its line in that list, in the same pull request. Deleting a check, or narrowing what it reads, is weakening a gate; an
exception added to `scripts/checks/just-check-matches-ci.sh` carries its reason.

## `.github/workflows/`

`ci.yml` runs the jobs `lint`, `test`, `changes`, `bootstrap-smoke`, and `zizmor`; the PR-title, labeling, and security workflows run beside it, and Dependabot
bumps the pinned `uses:` SHAs. A job or workflow added later is added to
[references/ci-jobs.md](references/ci-jobs.md) — what each runs, which contexts are
required, and when each fires — by the change that adds it.
Which layer holds what is the table in
[references/enforcement-layers.md](references/enforcement-layers.md); read it rather than
re-deriving it.

Every workflow follows a set of conventions — remote `uses:` pinned to a full SHA, a
narrow top-level `permissions:`, `persist-credentials: false`, a `pull_request`
`concurrency:` group, and a shell that stops at the first failure. Widening
`permissions:` or adding a workflow that writes needs sign-off. **REQUIRED:** before
editing a workflow, read
[references/workflow-conventions.md](references/workflow-conventions.md) for the full
list and which of it `actionlint`, `zizmor`, and `just check-harness` check.

## What no gate here sees

A Release build is only launched, not exercised: `just smoke` asserts that it starts and
stays alive for ten seconds on a simulator, and nothing more. The one XCUITest target,
`LaunchUITests/LaunchTests.swift` (`just uitest`), holds two tests:
`testLaunchedAppAddsOpensHidesAndDeletesAnItem` walks one launch through adding an item,
opening and closing the About sheet, opening the item's detail screen by tap and by deep
link (and an unknown item's not-found state), completing and hiding it, showing it
again, and deleting it in Edit mode, and runs Xcode's accessibility audit on the empty
list, the list with an item, the About sheet, the detail screen, the not-found state,
and the All Done state, in light appearance at the default text size;
`testAFailedTogglePresentsTheFailureOverTheDetailScreenAndOverASheet` asserts that a
failed save presents its alert over the detail screen, over the About sheet when the
failure arrives while the sheet is up, and again over the stack when a deep link closes
the sheet under the alert. They run on the one simulator
runtime the pinned Xcode ships, only locally — on an iPhone in `just check` when the
change touches the UI or app paths, and on an iPhone and an iPad in `just check-release`
(the iPad run skipped for an iPhone-only app) — never in CI. A regular-width iPad layout
is therefore seen only at `just check-release`, and multiple windows by no UI test. Dark mode, large text, and every other state go unaudited. Any other UI
behavior, and every `MyAppUI` code path, is outside the coverage floor and asserted by
no gate. Code under `#if os(iOS)` in the Swift package is tested only by local `just
test-ios` (inside `just check` when the change touches the platform-adapter paths, and
`just check-release`) — `swift test` builds the package for the host Mac — and the
coverage floor never sees it. CI records only the package tests and coverage on the
host: a pull request whose author skipped `just check` reaches review with no simulator
evidence. Nothing on a pull request's path runs `just analyze`, `just build-device`, or
`just smoke`, nor `just uitest` or `just test-ios` unless the diff touches their paths:
an unused declaration, a device-only compile break, a Release launch crash, or an
iOS-only test failure merges unseen and is found at the next `just check-release`.
Nothing re-verifies `main` on macOS after a merge until someone runs `just
check-release` there, so two pull requests that pass separately can break `main`
together. Nothing runs the app or the package tests on a
physical device (`just build-device` only compiles and links Release for one, unsigned,
and checks the bundle holds `PrivacyInfo.xcprivacy` declaring every required-reason API
the linked executable uses; nothing installs it), or on any iOS release but the one the pinned Xcode ships: the
local simulators run the Xcode-pinned runtime only. Info.plist usage-description strings,
entitlements, and signing settings are unchecked. The privacy manifest is held to the
code twice: by a textual scan of the shipped sources on every pull request
(`RequiredReasonAPITests`, the fast signal) and by the linked binary's imports and
selectors at `just build-device` (the authority: no pull-request gate runs it,
`just check-release` does, and an author who adds a required-reason call or edits
`App/PrivacyInfo.xcprivacy` runs `just build-device` directly) —
why both, and what each misses, is
[references/enforcement-layers.md](references/enforcement-layers.md) › Gaps. A
required-reason call inside an embedded framework or reached through `dlsym`, and
whether a declared reason is the right one, are unchecked. Each is a place a change can be wrong
while every gate passes; a gate proposed to close one is a real gate change and belongs
in the PR as one. What every local layer misses — a skipped hook, an edit on GitHub, a
tool other than Claude Code — is listed in
[references/enforcement-layers.md](references/enforcement-layers.md) › What no local
gate sees.
