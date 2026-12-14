# Ref lookup

People read **LaconIQ Corridor**.

Click, set-value, focus, and type load one `ElementLocator` for a ref from a session file. `DesktopService.resolveLocator` in `Sources/LaconiqCore/Service/DesktopService.swift` calls `ReferenceStore.getLocator` in `Sources/LaconiqCore/Persistence/ReferenceStore.swift`. The key in `SessionRecord.locators` is the ref string.

## Which call looks up the ref

`click`, `setValue`, `focus`, and `type` each set `activeSession` to `sessionId ?? configuration.defaultSessionId`. `DesktopServiceConfiguration.defaultSessionId` is `default`.

`assertSessionNotUnderTakeover` runs before the lookup. When `SessionLockManager` reports `controlState` `human_takeover`, the method throws `ServiceError.humanTakeoverActive`. `code` is `HUMAN_TAKEOVER_ACTIVE`. The session file stays unread.

`resolveLocator(refId:sessionId:)` then calls `getLocator` with `sessionId ?? configuration.defaultSessionId`. The four methods pass `activeSession`, so the argument is that session string.

`corridor click`, `corridor set-value`, and `corridor focus` call those methods. The session on the command is `--session`, `-s`, or `--session-id`, and an omitted session is `default`. `desktop_click`, `desktop_set_value`, and `desktop_focus` pass `session_id` or `sessionId`. An omitted MCP session leaves the argument nil, and the service uses `default`. The MCP launch in `Sources/laconiq-corridor/main.swift` and `Sources/laconiq-corridor/MCPServer.swift` builds `DesktopService` with the configuration default.

A call that includes `approval_ticket` goes to `executeTicket`. That function reads `consumedTicket.locator` after it consumes the ticket. It compares the call's ref with `ticket.refId`. The retry uses the locator stored on the ticket.

Press builds its locator from the app and the combo. That locator is described in [Press locator](press-locator.md).

## The file and the key

`getLocator` holds `internalLock` for the lookup. A session string takes the explicit-session branch. `validateSessionId` accepts a non-empty id of at most 64 characters made of letters, digits, `-`, and `_`. `loadSessionUnlocked` reads `session-<sessionId>.json` under `CorridorIdentity.storageDirectoryURL`: `$TMPDIR/laconiq-corridor-<uid>`, or `/tmp/laconiq-corridor-<uid>` when `TMPDIR` is unset. `<uid>` is `getuid()`. The file layout is in [Session files](session-file.md).

`save` writes each locator under `loc.refId`. A snapshot stores the full id, such as `@s1:e2`. How that id is built is in [Locator id format](ref-format.md). The action lookup uses the ref argument as that dictionary key.

`loadSessionUnlocked` deletes the file and throws `ReferenceStoreError.sessionExpired` when `SessionRecord.isExpired` is true. That check is `Date().timeIntervalSince1970 > expiresAt`. A record still inside the window is the map the lookup reads.

## A stored ref

The key is present and `ElementLocator.isExpired` is false. `isExpired` uses the same comparison: `expiresAt` is still current when it is greater than or equal to `Date().timeIntervalSince1970`. `getLocator` returns that `ElementLocator`. `resolveLocator` returns it to the action.

The CLI runner and both MCP launches set `requireApprovalForMutations` to true. `click`, `setValue`, `focus`, and `DesktopService.type` then pass this locator to `createApprovalTicket` and return `approvalRequired`. `performClick`, `performSetValue`, `performFocus`, and `performType` run when that flag is false. They also run on the approved retry, from the locator on the ticket. Terminal `type` writes the ticket from this same lookup in the command, as the next section describes.

`type` checks `allowPhysicalKeyboard` after the lookup returns. The keyboard error is `ServiceError.pilotKeyboardDisabled`.

## A miss

The session file loads, the record is unexpired, and `locators` has no entry for the ref. `getLocator` returns nil. `resolveLocator` throws `ServiceError.elementNotFound(refId:)`.

`code` is `ELEMENT_NOT_FOUND`. The exit code is `3`. `errorDescription` is:

`ELEMENT_NOT_FOUND: Element with reference ID '<refId>' not found. Next: capture a fresh snapshot, then retry with a new ref.`

The terminal catch for `ServiceError` prints that through `printJSONError`. `code` and `error_code` are both `ELEMENT_NOT_FOUND`. `message` and `error` are the description. `ok` is false.

`MCPServerEngine.mapServiceError` returns that code and description for a `ServiceError`. The tool result sets `error.code`, `error_code`, and both message fields to them, with `ok` false. The result shape for a missing target is in [Missing targets](not-found.md).

The stored snapshot key is the full id. A caller string such as `e4` is a different key, so it takes this nil return.

## Terminal type

`corridor type` without `--approval-ticket` calls `getLocator(refId:sessionId:)` itself when the service is `DesktopService`. The session argument is the command session. A nil result throws the same `ServiceError.elementNotFound`.

The runner sets `requireApprovalForMutations` to true, so a hit calls `approvalStore.createTicket` with that locator and returns. `extendLocatorLifetime` follows, with `try?`. `service.type` runs when the flag is false, and that method looks up the ref again inside `resolveLocator`.

A throw from this first `getLocator` is a `ReferenceStoreError`. The command catch maps it with `ServiceError.from(refStoreError:)`. A missing file becomes `SESSION_NOT_FOUND`. `readSessionRecord` sets the id on that error to the file name with `.json` removed, so a missing `session-default.json` reports session `session-default`. The description is:

`SESSION_NOT_FOUND: Session 'session-default' not found. Next: capture a snapshot in that session, then retry.`

`resolveLocator` catches `sessionNotFound` and `locatorNotFound` and throws `elementNotFound` with the ref. Click, set-value, focus, MCP type, and `DesktopService.type` report `ELEMENT_NOT_FOUND` when the session file is missing. `getLocator` returns nil for a missing key. `extendLocatorLifetime` is the method that throws `locatorNotFound`.

## Expiry and an invalid session id

An expired locator is present in the map and `isExpired` is true. `getLocator` throws `ReferenceStoreError.locatorExpired(refId:expiredAt:)`. `resolveLocator` maps that through `ServiceError.from(refStoreError:)` to `ServiceError.locatorExpired`. `code` is `LOCATOR_EXPIRED`. The description names the ref and `expiresAt`:

`LOCATOR_EXPIRED: Locator '<refId>' expired at <expiresAt>. Locators last 15 minutes, the same window as approval tickets. Next: capture a fresh snapshot, then retry.`

Save drops an expired locator before it writes the file. That filter is in [Locator expiry](locator-expired.md). The lookup throws when the key is still in a file and the clock is past `expiresAt`.

An expired session throws `sessionExpired` from `loadSessionUnlocked` before the key is read. `resolveLocator` maps it to `SESSION_EXPIRED`. The description names the session id and `expiresAt`.

An id that fails `validateSessionId` throws `ReferenceStoreError.invalidSessionId` before the file is read. The service error is `INVALID_SESSION_ID`.

## Verify

`verifyState` calls `try? resolveLocator` with the same session rule. A nil locator and any throw from `resolveLocator` share one result. When `expectedValue` and `expectedRole` are both nil, the outcome is `confirmed`, the message is `Target element '<refId>' confirmed absent from session.`, and `verifiedState` status is `absent`. When `expectedValue` or `expectedRole` is set, the outcome is `notCompleted`, the message is `Target locator '<refId>' not found in session '<activeSession>'.`, and the status is `locator_not_found`. The choice reads `expectedValue` and `expectedRole`. `corridor verify` and `desktop_verify_state` call `verifyState`.

## A nil session argument

`getLocator` has more branches when `sessionId` is nil. `extractSessionId` drops a leading `@` and keeps the text before the first `:`. That text has to pass `validateSessionId`. The function then tries to load `session-<that text>.json` and read the full ref as the key. A failed load is skipped. A loaded map with the key returns the locator, or throws `locatorExpired` when that value is expired. A loaded map without the key continues.

The next try is `session-default.json`, with the same key check. The last try is `listActiveSessionsUnlocked`, which returns unexpired session ids sorted. The first stored, unexpired match is returned. A scan that finds no key returns nil.

Click, set-value, focus, type, and verify pass a session string, so the call reads the named session file.

## The live element

When the action reaches the macOS driver, `performClick`, `performSetValue`, `performFocus`, and `performType` in `Sources/LaconiqMacOS/MacOSAccessibilityDriver.swift` call `RefRegistry.shared.resolve(refId: locator.refId)`. A miss throws `DriverError.elementNotFound`. `ServiceError.from(driverError:)` maps that to `elementNotFound`, the same `ELEMENT_NOT_FOUND` text as a missing session key.

`RefRegistry.resolve` in `Sources/LaconiqMacOS/RefRegistry.swift` returns the `AXUIElement` stored for that string. When the string has no `:` and no leading `@`, and a snapshot is active, it also looks up `@`, the active snapshot id, `:`, and that string.

With approval required, the first call returns the ticket after the session lookup. The live-element lookup runs on the retry, from the locator saved on the ticket.

See [Session files](session-file.md), [Locator id format](ref-format.md), [Missing targets](not-found.md), [Locator expiry](locator-expired.md), and [Press locator](press-locator.md).
