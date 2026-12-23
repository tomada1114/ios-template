---
name: tdd
description: >
  Work test-first in Core - write a failing Swift Testing test, see it fail, make the
  smallest change that passes, refactor, and stay above the coverage floors. Use when
  adding or changing any behavior in Core, a view model's action or state, a domain rule,
  an error case, or a retry or timing policy, when fixing a bug, or when coverage falls
  below a floor. How one test is written and where it goes is writing-tests.
---

# Test-Driven Development

**Owns:** the order of work for a behavior change in `MyAppCore`, the module the
coverage floors measure. **Does not own:** where a test goes, its expected values,
fakes, and contracts (`writing-tests`); how Core is shaped so a test can reach it
(`designing-core-logic`'s `references/conventions.md`); changing a floor
(`changing-gates`).

## The loop

- A behavior change in Core starts with a failing Swift Testing test in
  `Tests/MyAppCoreTests`. Run `just test-fast <SuiteName>` and see it fail (a compile
  error for a symbol that does not exist yet counts): a test that has never failed
  proves nothing, however obvious the failure seems.
- Write the smallest implementation that passes, rerun `just test-fast`, then refactor
  while it stays green. Finish with `just test`: `test-fast` skips the 80% line / 75%
  function floors, which only `just test` enforces.
- Below a floor, add tests for the code you added. Never lower the floor, exclude a
  path, or move logic out of Core to dodge it.
- The test and its implementation land in the same commit; a red test is never
  committed alone.
- A Core test uses plain `import MyAppCore`, never `@testable import`: it exercises the
  API the rest of the app calls, so an internal can be renamed without touching a test.
  A test that seems to need an internal is testing a detail (test the behavior it
  produces) or has found a declaration another module needs — make that `package`
  (the `writing-swift` skill › Access Control).
- Logic that wants to live in `MyAppUI`, `MyAppPlatform`, or `App/` belongs in Core
  instead: if a view needs an `if`, or an adapter seems to need a test for a decision,
  the condition moves into Core. An adapter's contract run is evidence for the adapter,
  never the red test this loop starts from.
- A bug fix starts the same way: the first test reproduces the bug and fails because of
  it, and it stays as the regression test.
