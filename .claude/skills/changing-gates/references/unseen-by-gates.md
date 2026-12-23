# What no gate here sees

Read from [SKILL.md's section of the same name](../SKILL.md#what-no-gate-here-sees) when
the question is whether a gate would have caught a change, or before proposing a gate
that closes one of these. Each is a place a change can be wrong while every gate passes; a
gate proposed to close one is a real gate change and belongs in the PR as one. Why the
slow checks wait for `just check-release`, and what each of the two privacy-manifest checks
misses, is [enforcement-layers.md](enforcement-layers.md) › Gaps.

## The running app

- **Release:** a Release build is only launched, not exercised. `just smoke` asserts that
  it starts and stays alive for ten seconds on a simulator, and nothing more.
- **The UI:** the one XCUITest target, `LaunchUITests/LaunchTests.swift` (`just uitest`),
  holds two tests. `testLaunchedAppAddsOpensHidesAndDeletesAnItem` walks one launch through
  adding an item, opening and closing the About sheet, opening the item's detail screen by
  tap and by deep link (and an unknown item's not-found state), completing and hiding it,
  showing it again, and deleting it in Edit mode. It runs Xcode's accessibility audit on
  the empty list, the list with an item, the About sheet, the detail screen, the not-found
  state, and the All Done state, in light appearance at the default text size.
  `testAFailedTogglePresentsTheFailureOverTheDetailScreenAndOverASheet` asserts that a
  failed save presents its alert over the detail screen, over the About sheet when the
  failure arrives while the sheet is up, and again over the stack when a deep link closes
  the sheet under the alert.
- **What those tests leave out:** dark mode, large text, and every other state go
  unaudited, and no UI test opens multiple windows. Any other UI behavior, and every
  `MyAppUI` code path, is outside the coverage floor and asserted by no gate.
- **iPad:** the UI tests run on an iPhone in `just check` when the change touches the UI or
  app paths, and on an iPhone and an iPad in `just check-release` (the iPad run skipped for
  an iPhone-only app), so a regular-width layout is seen only there.

## Devices and iOS versions

- Nothing runs the app or the package tests on a physical device. `just build-device` only
  compiles and links Release for one, unsigned, and checks the bundle holds
  `PrivacyInfo.xcprivacy` declaring every required-reason API the linked executable uses;
  nothing installs it.
- Nothing runs on any iOS release but the one the pinned Xcode ships: the local simulators
  run the Xcode-pinned runtime only.
- Code under `#if os(iOS)` in the Swift package is tested only by local `just test-ios`
  (inside `just check` when the change touches the platform-adapter paths, and in
  `just check-release`): `swift test` builds the package for the host Mac, and the coverage
  floor never sees it.

## A pull request's path

- CI runs no simulator check. It records only the package tests and coverage on the host,
  so a pull request whose author skipped `just check` reaches review with no simulator
  evidence.
- Nothing on a pull request's path runs `just analyze`, `just build-device`, or
  `just smoke`, nor `just uitest` or `just test-ios` unless the diff touches their paths:
  an unused declaration, a device-only compile break, a Release launch crash, or an
  iOS-only test failure merges unseen and is found at the next `just check-release`.
- Nothing re-verifies `main` on macOS after a merge until someone runs
  `just check-release` there, so two pull requests that pass separately can break `main`
  together.

## Settings and the privacy manifest

- Info.plist usage-description strings, entitlements, and signing settings are unchecked.
- The privacy manifest is held to the code twice: by a textual scan of the shipped sources
  on every pull request (`RequiredReasonAPITests`, the fast signal) and by the linked
  binary's imports and selectors at `just build-device` (the authority). No pull-request
  gate runs the second; `just check-release` does, and an author who adds a
  required-reason call or edits `App/PrivacyInfo.xcprivacy` runs `just build-device`
  directly.
- A required-reason call inside an embedded framework or reached through `dlsym`, and
  whether a declared reason is the right one, are unchecked.
