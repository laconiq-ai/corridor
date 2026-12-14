# Expired locators

People read **LaconIQ Corridor**.

`ReferenceStore.save` in `Sources/LaconiqCore/Persistence/ReferenceStore.swift` removes expired locators after it merges the session map and before the capacity trim. `DesktopService.snapshot` in `Sources/LaconiqCore/Service/DesktopService.swift` is the call site. It passes `captureResult.locators`, the active session id, `resolvedApp.pid`, and `resolvedApp.bundleId`. The returned `SessionRecord` is left unread.

## The map before the filter

`save` takes `now` from `Date().timeIntervalSince1970`. It loads `session-<sessionId>.json` when the file exists. A readable record whose `isExpired` is false supplies the starting map. `SessionRecord.isExpired` is the current time greater than the record's `expiresAt`. A missing file, a read that fails, or an expired record supplies an empty map. The locators in an expired session file stay outside this map. That happens before the filter and before the capacity trim. The write at the end of `save` replaces that file with the new record.

Each locator in the call is stored under its `refId`. The same `refId` already in the map leaves the locator from the call in the map.

## The removal

`save` then keeps the locators whose `ElementLocator.isExpired` is false:

`mergedLocators = mergedLocators.filter { !$0.value.isExpired }`

`ElementLocator.isExpired` in `Sources/LaconiqCore/Driver/DriverTypes.swift` is the current time greater than that locator's `expiresAt`. The property reads `Date().timeIntervalSince1970` during the filter. A locator whose `expiresAt` equals the current time stays. A locator with an earlier `expiresAt` leaves the map, whether it was loaded from the session file or passed in the call. When the call stores an expired locator under a `refId` already in the map, the filter removes that `refId`.

The comment above this statement is `1. Purge expired locators`.

## Before the capacity trim

The next statement is the capacity trim. The comment above it is `2. Enforce bounded capacity: max 500 locators (FIFO eviction)`. The check is `mergedLocators.count > configuration.maxLocatorsPerSession`. That count is the size of the map after the filter. Inside the `if`, `save` sorts that same map. An expired locator has already left the map, so it is outside the count and outside the sort.

When the count is greater than the limit, `save` sorts the locators that remain by `createdAt` ascending, with `$0.createdAt < $1.createdAt`, and removes `sorted.prefix(count - maxLocatorsPerSession)` by `refId`. [Locator trim](trim.md) records which of those remaining locators the cap drops. A count equal to the limit writes every locator still in the map. [Locator capacity](capacity.md) records the stored limit. The default is 500, and the initializer stores `max(1, min(maxLocatorsPerSession, 1000))`.

## The file

`save` builds the `SessionRecord` from the map that remains. The record's `expiresAt` is `now + configuration.defaultTTL`, using the `now` taken before the filter. `writeSessionRecordAtomic` replaces `session-<sessionId>.json`, and `save` returns that record. The returned `locators` are the map after the filter, and after the trim when the count was past the limit.

`getLocator` reads a locator still stored in the file. When the session record is inside its own `expiresAt` and that locator's `isExpired` is true, the read throws `ReferenceStoreError.locatorExpired`. The session file stays, and that locator stays in `locators`, until a later `save` writes the filtered map. [Expiry](expiry.md) records that read.
