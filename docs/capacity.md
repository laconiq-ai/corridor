# Locator capacity

People read **LaconIQ Corridor**.

`ReferenceStoreConfiguration.maxLocatorsPerSession` is how many locators one session file keeps. In `Sources/LaconiqCore/Persistence/ReferenceStore.swift`, `ReferenceStoreConfiguration.default` sets that property to 500, and the initializer argument defaults to 500. `ReferenceStore()` uses that default. `DesktopService` defaults its store to `ReferenceStore()`. These three call sites leave that argument unset, so each store keeps 500:

- `main.swift` in `Sources/laconiq-corridor`
- `MCPServer.init` in `Sources/laconiq-corridor/MCPServer.swift`
- `CLIRunner.execute` in `Sources/LaconiqCore/CLI/CLIRunner.swift`

## The clamp

The initializer stores `max(1, min(maxLocatorsPerSession, 1000))`.

A requested count from 1 through 1000 is stored as given. A requested count below 1 is stored as 1. A requested count above 1000 is stored as 1000. The default 500 sits inside that range, so `ReferenceStoreConfiguration.default` holds 500. A later save uses the stored value.

## When the count is past the stored limit

`ReferenceStore.save` starts from the locators already in the session. Each locator in the call is stored under its `refId`, and a locator with the same `refId` replaces the earlier one. A locator whose `isExpired` is true is then removed. `isExpired` is true when the current time is greater than that locator's `expiresAt`.

When the count that remains is greater than `maxLocatorsPerSession`, `save` sorts those locators by `createdAt` ascending and removes the first `count - maxLocatorsPerSession` of them. The comparison uses `createdAt` alone. The map is keyed by `refId`, and each removal uses that locator's `refId`. `save` writes the session file and returns that `SessionRecord`. The returned `locators` count equals the stored limit.

A count equal to the stored limit is written and returned with those locators still in it.

`save` is `@discardableResult`. `DesktopService.snapshot` is the caller. It leaves the returned record unread and returns the snapshot from the capture. The trim stays in the session record.

`ReferenceStoreError.capacityExceeded(maxAllowed:requested:)` is a declared case. Its description is `Session locator capacity exceeded: max <maxAllowed>, requested <requested>.` No file in this tree constructs that case. A save past the limit returns the trimmed `SessionRecord`.

The other bounds are in [Caps](caps.md).
