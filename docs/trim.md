# Locator trim

People read **LaconIQ Corridor**.

`ReferenceStore.save` in `Sources/LaconiqCore/Persistence/ReferenceStore.swift` is where a session drops locators once the count is past the cap. The cap is `configuration.maxLocatorsPerSession`. [Locator capacity](capacity.md) records the default of 500 and the clamp that stores a value from 1 through 1000.

## The locators in the count

`save` loads `session-<sessionId>.json` when the file exists. A readable record whose `isExpired` is false supplies the starting map. `SessionRecord.isExpired` is the current time greater than the record's `expiresAt`. A missing file, a read that fails, or an expired record supplies an empty map. The locators in an expired session file stay outside this count. The write at the end of `save` replaces that file with the new record.

The call's locators are written into the map under `refId`. The same `refId` later in the call, or already in the map, leaves the locator from the call in the map. That object carries its own `createdAt`.

`save` then removes every locator with `ElementLocator.isExpired` true. That property is the current time greater than the locator's `expiresAt`. A locator whose `expiresAt` equals the current time stays. The count the cap sees is the size of the map after this removal.

The cap check is `count > maxLocatorsPerSession`. A count equal to the cap writes every locator still in the map.

## Locators the cap drops

When the count is greater than the cap, `save` sorts `mergedLocators.values` by `createdAt` ascending, with `$0.createdAt < $1.createdAt`. It drops `sorted.prefix(count - maxLocatorsPerSession)`: the locators with the earlier `createdAt`. Each one is removed with `removeValue(forKey:)` on its `refId`. The map is keyed by `refId`.

Equal `createdAt` values keep the relative order of `mergedLocators.values`. `sorted(by:)` is stable, and the predicate reads `createdAt` alone, so a tie stays in that values order. The cut can fall inside one `createdAt`. The locators from that tie that sit in the prefix are the ones removed.

## Locators the cap keeps

The locators still in the map after those removals are the ones kept. Their number equals `maxLocatorsPerSession`. They are the remainder of the same sorted list: the ones with the later `createdAt`, and, where `createdAt` is shared, the ones that sat after the prefix in `mergedLocators.values`.

The sort reads the `createdAt` already on each locator. `save` leaves that field as it is. `ElementLocator` defaults `createdAt` to the time the locator is initialized. `AXElementReader` and `MockAccessibilityDriver.captureSnapshot` build locators and leave `createdAt` to that default, so a capture stores the time each locator was built. A locator already in the file keeps the `createdAt` from the file until a call replaces its `refId`. `extendLocatorLifetime` copies `createdAt` through `withExpiresAt`. The cap trim is the block in `save`.

## The record on disk

`save` puts the remaining map on the `SessionRecord`, writes the session file, and returns that record. The returned `locators` are the kept set. A removed `refId` is absent from the map.

`DesktopService.snapshot` is the call site. It leaves the returned record unread. The trimmed map is what the session file holds.

`ReferenceStoreError.capacityExceeded(maxAllowed:requested:)` is a declared case. Its description is `Session locator capacity exceeded: max <maxAllowed>, requested <requested>.` No file in this tree constructs that case. A save past the cap returns the trimmed `SessionRecord`.
