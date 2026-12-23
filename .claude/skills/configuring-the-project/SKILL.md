---
name: configuring-the-project
description: >
  Change project, package, or toolchain configuration - whether a dependency may be added
  and under which license, version requirements and Package.resolved, project.yml and
  project generation, a value that differs between Debug and Release, local device
  signing, and how the Xcode and CLI tool pins move. Use when editing project.yml,
  Package.swift, Package.resolved, mise.toml, .xcode-version, or an xcconfig, when
  considering a third-party package, when adding a per-environment setting such as an API
  URL, or when bumping a tool. Relaxing a lint rule or a coverage floor is changing-gates.
---

# Configuring the Project

**Owns:** what goes into the project, package, and toolchain configuration. **Does not
own:** a file that enforces a rule (`changing-gates`); landing a bot's bump
(`merging-dependency-prs`); capabilities, entitlements, and the device family
(`starting-an-app`).

## Dependency Policy

- The template ships with no package dependencies, and stays that way unless the app
  truly needs one: each one adds supply-chain risk and a platform floor to track
- Before adding a dependency, record in the pull request why it passes each of these
  (a new dependency also needs human sign-off — AGENTS.md › Security and human approval):
  - **Need** — why a small hand-written type, the Swift standard library, or Foundation
    cannot do the job
  - **Continuity** — recent releases, and more than one maintainer or an organization
    behind it
  - **License** — in the allow-list below
  - **Weight** — the direct and transitive package count after `swift package resolve`
  - **Build-time code** — whether it ships a binary target or a build/command plugin (code
    that runs at build time); either needs explicit human approval
  - **Platforms** — its platform floor is at or below **both** of this package's
    `.iOS(.v27)` and `.macOS(.v27)` (`platforms:` in `Packages/MyAppKit/Package.swift`):
    the package also builds on the host for `swift test`
    (AGENTS.md › Architecture)
  - **Advisories** — no open security advisory against the version being added
- Allowed licenses (SPDX): MIT, Apache-2.0, BSD-2-Clause, BSD-3-Clause, ISC, 0BSD, Zlib.
  `.github/workflows/dependency-review.yml` enforces this exact list (`allow-licenses`) on
  every pull request — change both together; a per-package exception goes in its
  `allow-dependencies-licenses` with a comment giving the reason
- Commit `Package.resolved` in the same commit as the dependency change, so the pinned
  versions always match `Package.swift`

## Version Requirements

- Declare a dependency with `.upToNextMajor(from:)` by default: the committed
  `Package.resolved` pins the exact version, so a range plus the resolved file reproduces
  the build
- Add or bump one by editing `Package.swift` and running `swift package resolve` (or
  `swift package update <Name>`) inside `Packages/MyAppKit` — never hand-edit
  `Package.resolved`: a hand-written entry states a revision nobody verified
- Verify with `CHECK_ALL=1 just check`: a dependency can break either simulator check

## Gates

Lowering a coverage floor or relaxing a SwiftLint or SwiftFormat rule is weakening a
gate: it needs the sign-off in AGENTS.md › Security and human approval, and the
`changing-gates` skill covers how to make such a change.

## Project Generation

- `project.yml` is the source of truth; `MyApp.xcodeproj` is generated and gitignored —
  never hand-edit or commit it
- After changing `project.yml`, run `just generate && just build`. A change to the URL
  scheme or the bundle identifier also runs `just test`: `DeepLinkTests` and `AppLogTests`
  hold Core's copies to `project.yml`

## Per-configuration values

- A value that differs between Debug and Release — the API base URL is the shipped one —
  is a build setting in both `Config/Debug.xcconfig` and `Config/Release.xcconfig`
  (`API_BASE_URL`), never in `project.yml`'s `settings:`, where a target setting would
  override both files
- `project.yml`'s `info.properties` expands it into `Info.plist` under one key
  (`APIBaseURL: $(API_BASE_URL)`); `App/` reads `Bundle.main.infoDictionary` once and
  Core's `AppConfiguration` parses it, with the key as a constant
  (`AppConfiguration.apiBaseURLKey`). A base URL is `https` with a host and no user,
  password, query, or fragment. `AppConfigurationTests` fails when the key, the
  setting's name, or either file's value drifts. A new value adds a property, a key
  constant, and its tests there, not a second reader
- `//` starts an xcconfig comment, so `https://api…` silently becomes `https:`; write
  `https:/$()/api…`, an empty expansion between the slashes. `AppConfiguration`
  rejects the truncated value, and the app stops at launch on it, so `just smoke`
  catches a broken Release value
- Template values use `.invalid` hosts, which never resolve; the app's real servers are
  its own decision
- Never a secret: both xcconfigs are committed and `Info.plist` ships readable inside
  the app. A token or key goes through the `SecureStoring` port (`persisting-data`)
- Verify with `just generate && just build`, `just test`, and `just smoke` (Release)

## Local Signing Identity

- `DEVELOPMENT_TEAM` for device runs (`just run-device`) lives only in the gitignored
  `Config/Local.xcconfig`, which `Config/Debug.xcconfig` includes with `#include?`;
  `Config/Release.xcconfig` never includes it
- A tracked file never holds a team ID or a provisioning profile name — not
  `project.yml`, not either committed xcconfig, not a workflow. Setting
  `DEVELOPMENT_TEAM` in `project.yml`, even empty, overrides the xcconfig and silently
  breaks `Local.xcconfig`
- Never read `Config/Local.xcconfig`; `scripts/run-device.sh` checks the resolved team
  through `xcodebuild -showBuildSettings`, for emptiness only, and never prints it
- Editing `Config/Debug.xcconfig` or `project.yml`'s `configFiles` touches signing and
  needs the owner's sign-off (AGENTS.md › Security and human approval); verify it with
  `just generate && just build`, then `just run-device` on a connected phone (owner-run)
- See `docs/running-on-device.md`

## Toolchain Pinning

- `.xcode-version` is the single source of truth for the CI Xcode pin (every macOS job
  derives `DEVELOPER_DIR` from it, through `.github/actions/select-xcode`); CLI tools are
  pinned in `mise.toml`. The values live in those files — never restate one elsewhere
- This section is the one statement of the pin-bump policy; `mise.toml`, the
  `changing-gates` skill, and `check-pr-title.yml` point here rather than restate it
- A `mise.toml` pin is an exact version: never use `latest`, never bump by hand. After
  any `mise.toml` change, `mise install`, then `just check` (`mise.toml` is on both
  simulator checks' path lists)
- Bot-bumped pins arrive as bot PRs, never by hand: Dependabot (`.github/dependabot.yml`)
  for SwiftPM (`Packages/MyAppKit/Package.resolved`, prefix `deps:`) and GitHub Actions
  (prefix `ci:`), Renovate (`.github/renovate.json`, `enabledManagers` `mise` and
  `custom.regex`, prefix `deps:`) for `mise.toml` and `GITLEAKS_VERSION` in
  `.github/workflows/gitleaks.yml` — Renovate cannot rewrite `GITLEAKS_SHA256`, so a
  human updates it on that PR, as the PR's body notes say. CI on the PR is the gate;
  merge when it is green. A SwiftLint or SwiftFormat bump may fire new rules — fix the
  code on that PR, never skip the bump (landing these PRs, and the human approval
  merging them needs: the `merging-dependency-prs` skill)
- Both wait 7 days after a release (Dependabot's `cooldown.default-days`, Renovate's
  `minimumReleaseAge`) before opening a PR, so a compromised fresh release has time to be
  pulled; note that SwiftPM itself has no resolver-level cooldown, so fresh installs are
  only protected by the committed `Package.resolved`
- `.xcode-version` is the one hand-bumped pin: neither bot has an ecosystem for it, and
  the value must name an Xcode that GitHub's macOS runner image actually installs
  (`/Applications/Xcode_<version>.app`), which no release feed tracks. Bump it by hand in
  a `ci:` PR once the runner image ships the new Xcode, and let the PR's macOS jobs prove
  the path exists. A new Xcode major can arrive on its own image label before the
  `macos-<N>` label carries it (Xcode 27 ships on `xcode-27`, `macos-26` stops at 26.x),
  so the bump also moves every macOS job's `runs-on:` to the label that installs it
- `.github/workflows/check-pr-title.yml` accepts the bots' prefixes (`deps`, `ci`); a
  prefix change in either bot config changes that list in the same PR.
  `scripts/checks/dependency-bots-agree.sh` (`just check-harness`) fails while a bot's
  prefix is missing or not a listed type, or the two bots' cooldowns disagree
