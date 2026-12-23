# Conventions for adapters

An adapter translates and never decides. It sits outside the coverage floor, so any
branch on domain values belongs in Core, where a test sees it. Fakes and contracts are
the `writing-tests` skill; where SwiftData may appear and how a schema changes is
`persisting-data`'s "Rules for the store"; reaching a new iOS framework, a permission, or
an `Info.plist` key is [SKILL.md](../SKILL.md).

## Adapters

- An adapter implements a `Sendable` port Core declares. Core value types go in and come
  out; nothing framework-typed crosses the port.
- Its shape follows the `writing-swift` skill › Concurrency: an actor, or a `Sendable`
  struct holding only `Sendable` values.
- An iOS-only call sits inside `#if os(iOS)` around the smallest translation that needs
  it, never around a decision, and so does its test.

## Mapping framework errors

Mapping a framework error to the Core enum the port declares is translation; what the
app does about it is Core's (`designing-core-logic`'s `references/conventions.md` ›
Errors). Convert at the call site.

- **SwiftData:** `SwiftDataTodoRepository` catches `save()` and `fetch(_:)` failures and
  throws `.storageFailure`, or `.notFound` / `.corruptedRecord` where the adapter itself
  decides the case (no record found, a stored record `TodoItem` rejects). A failed save
  calls `modelContext.rollback()` first, or the pending change would be written by the
  next successful save. `storageFailure(_:during:)` logs the framework error `.private`
  under `AppLog.persistence`, since SwiftData's messages can quote stored values.
- **Foundation (`NSError`, `CocoaError`):** map by `code` for the codes the adapter
  knows and send every other code to the domain's general failure case. Log `domain` and
  `code` with `privacy: .public`; `localizedDescription` and `userInfo` never enter a
  payload, since they can carry paths and user content.
- **`URLError`:** `URLSessionHTTPClient.clientError(for:)` maps `.cancelled` to
  `cancelled`, no usable connection (`.notConnectedToInternet`, `.cannotFindHost`, …)
  to `notConnected`, `.timedOut` to `timedOut`, and every other code to
  `transport(code:)`. A `CancellationError` also maps to `cancelled`, the one failure the
  adapter does not log.
- **Security (`OSStatus`):** `KeychainSecureStore.storeError(for:)` maps
  `errSecInteractionNotAllowed` to `deviceLocked` and every other status to
  `storageFailure(status:)`. `errSecItemNotFound` is not an error at the call site: a
  read answers `nil`, a delete succeeds, and a write falls through to `SecItemAdd` —
  whose `errSecDuplicateItem` (another writer got there between the two calls) is
  answered by one more update (`writeStatus(update:add:)`), not reported. The
  log line carries the operation, the key's name, and the status, all `.public` — never
  the value, at any privacy level.
- An SDK-owned enum (an `NSError` code, an imported C enum) is the one place a `switch`
  takes `default:` or `@unknown default:`; the unknown case is logged and never answers
  the permissive case.

## Verifying

`just test` runs every Platform test whose framework runs on the host (SwiftData with an
in-memory store does; `SwiftDataTodoRepositoryTests` asserts `.corruptedRecord` for a
record that breaks the title invariant) and the contracts against both the fake and the
adapter. `just test-ios` runs what sits behind `#if os(iOS)`; `just build` when `App/`
wires the adapter. `KeychainSecureStore` is the exception to "against both": no test
runner may store a Keychain item, so `just test` checks only what needs no Keychain — its
status mapping, its write's call sequence, and its query and attribute dictionaries —
and a change to it is shown in the running app (the `persisting-data` skill's
`references/secure-storage.md`).
