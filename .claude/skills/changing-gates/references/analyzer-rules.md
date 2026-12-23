# The analyzer rules

Read from [SKILL.md's `.swiftlint.yml` section](../SKILL.md#swiftlintyml) before editing
`analyzer_rules` or `scripts/analyze.sh`, or when `just analyze` flags something.

## Why the script builds its own compiler log

`just analyze` (`scripts/analyze.sh`) makes a clean `build-for-testing` of the app scheme
and of the package's `…-Package` scheme for the iOS Simulator, because:

- the analyzer needs every file's compile command, and an incremental build leaves
  up-to-date files out;
- `unused_declaration` counts a reference only from a file it analyzes: without the test
  targets an `internal` reached only through `@testable import` reads as unused, and
  without the iOS compile so does code reached only behind `#if os(iOS)`.

SwiftLint skips a file it has no compiler arguments for silently, so the script fails
(`ERR_ANALYZE_FILE_NOT_COMPILED`) when any Swift file under `App/`, `LaunchUITests/`, or a
package's `Sources/` or `Tests/` is in no compile command. Every local package under
`Packages/` with a `Package.swift` is built and analyzed, and a checkout path holding a
space is refused (`ERR_ANALYZE_PATH_HAS_SPACE`): SwiftLint splits a compile command on
spaces.

## Answering a finding

- `public` declarations are skipped (the rule's default): they are the package's API.
- A flagged declaration or import is removed in the code, by hand, never excluded or
  disabled; that would be weakening the gate. An import can be needed on macOS, which the
  iOS analysis does not compile, so `just test` follows.
- The analysis sees only one Debug iOS Simulator compile, so a declaration or import used
  only under `#if os(macOS)`, `#if !DEBUG`, or `#if !targetEnvironment(simulator)` is
  inactive there and can be flagged falsely. Do not delete that one: restructure it so the
  analyzed build references it, or report it in the pull request.
