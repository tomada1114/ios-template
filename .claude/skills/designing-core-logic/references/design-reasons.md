# Why the code is shaped this way

The reasoning behind the layers every app cut from this template starts with. The rules
themselves are `AGENTS.md`'s Architecture section; this file holds only the why. A change
that replaces one of these choices is a design change (`AGENTS.md`'s "Before changing the
architecture") and rewrites its entry here, in the present tense, in place of the old
reason.

## A thin app shell and one local Swift package

`App/` holds only the `@main` entry point, the composition root, and resources.
Everything real lives in the local package `Packages/MyAppKit`, split into `MyAppCore`,
`MyAppUI`, and `MyAppPlatform`, so the module boundaries are ones the compiler enforces,
and the package's tests run under plain `swift test` with no simulator — which is also
why the package builds for macOS (`AGENTS.md`'s Architecture section). Precedent:
pointfreeco's isowords.

## Core, UI, and Platform, and a coverage floor on Core only

`MyAppCore` holds all logic and imports no UI, persistence, or OS-integration framework;
`MyAppUI` holds thin views; `MyAppPlatform` holds the adapters that talk to the OS, each
behind a protocol Core declares, so a test substitutes a fake and `App/` decides which
implementation the app gets. A view cannot reach SwiftData and an adapter cannot reach a
view: the only place both halves meet is `App/`. The 80% line and 75% function coverage
floors (`scripts/coverage.sh`) apply to Core only, which is what makes a strict numeric
gate honest for a UI app instead of an invitation to write meaningless view tests
(`changing-gates`' `references/coverage-floor.md`).

## Feature folders, not feature targets

Core and UI code, and the tests and fakes beside it, is grouped by feature, with shared
infrastructure in named folders; the layout is `AGENTS.md`'s Architecture section. A
feature folder is where the next feature visibly goes, and it is what makes replacing
the worked example a folder delete per module rather than a hunt through a flat
directory. Keeping the root to the files every feature touches keeps that true, which is
why `ArchitectureBoundaryTests` holds it. A folder is not a SwiftPM target: a target per
feature would add an access boundary and a `Package.swift` edit for every feature, and
the layers already give the boundaries the compiler needs to enforce. Platform is
grouped by framework instead, because an adapter changes when its framework does, and
the adapters over one framework share what it opens (Persistence's one container).

## MVVM with `@MainActor @Observable` view models in Core

The view model is plain Swift that `swift test` drives in milliseconds, so every decision
a screen makes is unit-tested and coverage-gated; the view stays a thin renderer. How a
view model is shaped: [conventions.md](conventions.md) › View
models; how it is owned and wired: [view-models.md](view-models.md).

## No package dependencies

`Packages/MyAppKit/Package.swift` declares no package dependency. Every third-party
package is a supply-chain and upgrade cost, and an app template should not impose an
opinion about networking, persistence, or analytics frameworks: SwiftData, `URLSession`,
`UserDefaults`, and the Keychain are first-party and sit behind ports, and an app adds
what it needs.
A new dependency needs a human's sign-off (`AGENTS.md`'s "Security and human approval")
and passes the Dependency Policy in the `configuring-the-project` skill.

## Patterns not adopted

- **Combine for state** — the Observation framework replaces it.
- **Core Data** — SwiftData is its successor on this OS floor (`persisting-data`).

[conventions.md](conventions.md)'s "Deliberately not adopted" table
lists the rest, each with its reason; an app that adopts one rewrites that row and,
where it has one, the entry here.
