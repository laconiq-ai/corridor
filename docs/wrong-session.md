# Wrong session

People read **LaconIQ Corridor**.

`ReferenceStore.getLocator(refId:sessionId:)` returns nil when the requested session is loaded and `locators` has no entry for that ref id.

## The requested session

`getLocator` is in `Sources/LaconiqCore/Persistence/ReferenceStore.swift`. It holds `internalLock` for the lookup. A session string takes the explicit-session branch. `validateSessionId` accepts a non-empty id of at most 64 characters made of letters, digits, `-`, and `_`. `loadSessionUnlocked` reads `session-<sessionId>.json`. The file layout is in [Session files](session-file.md).

`loadSessionUnlocked` deletes the file and throws `ReferenceStoreError.sessionExpired` when `SessionRecord.isExpired` is true. That check is `Date().timeIntervalSince1970 > expiresAt`. A record still inside the window is the map the lookup reads. `save` stores each locator at `locators[loc.refId]`. The lookup uses the caller's ref string as that key. How the id is built is in [Locator id format](ref-format.md).

## The nil return

The session record is loaded and unexpired, and `locators[refId]` is missing. The guard returns nil:

```swift
guard let locator = session.locators[refId] else {
    return nil
}
```

That nil is the function result. The branches after the explicit session run when `sessionId` is nil. `extractSessionId` drops a leading `@` and keeps the text before the first `:`, and that text has to pass `validateSessionId`. The comment on that branch describes the ref as `@s<snapId>:e<index>`. The next branch reads `session-default.json`. The last branch walks unexpired session ids from `listActiveSessionsUnlocked`, which returns those ids sorted. A session argument has already returned from the explicit branch.

A ref saved under another session id is missing from this map. This call returns nil.

A present key whose `ElementLocator.isExpired` is false returns that locator. `isExpired` is false when `expiresAt` is greater than or equal to `Date().timeIntervalSince1970`. A present key whose `isExpired` is true throws `ReferenceStoreError.locatorExpired`. `extendLocatorLifetime` throws `ReferenceStoreError.locatorNotFound` when its map has no entry for the ref. The lookup that returns nil is `getLocator`.

## What the action shows

`DesktopService.resolveLocator` in `Sources/LaconiqCore/Service/DesktopService.swift` calls `getLocator` with `sessionId ?? configuration.defaultSessionId`. `DesktopServiceConfiguration.defaultSessionId` is `default`. `click`, `setValue`, `focus`, and `type` pass `activeSession`, which uses that same fallback. A nil result throws `ServiceError.elementNotFound(refId:)`.

`code` is `ELEMENT_NOT_FOUND`. The exit code is `3`. `errorDescription` is:

`ELEMENT_NOT_FOUND: Element with reference ID '<refId>' not found. Next: capture a fresh snapshot, then retry with a new ref.`

The terminal catch for `ServiceError` prints that through `printJSONError`. `code` and `error_code` are both `ELEMENT_NOT_FOUND`. `message` and `error` are the description. `ok` is false. `exit_code` and `exitCode` are both `3`. Standard error is `[ERROR] ServiceError ELEMENT_NOT_FOUND`.

`MCPServerEngine.mapServiceError` returns that code and description for a `ServiceError`. The failed tool result sets `error.code`, `error_code`, and both message fields to them, with `ok` false.

`corridor type` calls `getLocator(refId:sessionId:)` itself when the service is `DesktopService` and the command has no `--approval-ticket`. A nil result throws the same `ServiceError.elementNotFound` before a ticket is written.

The runner's session string starts as `default`. A global `--session`, `-s`, `--session=`, or `-s=` replaces it before the command is parsed. Click, type, and set-value also read `--session-id` on the command, and that value is the session when it is present. `desktop_click`, `desktop_type`, `desktop_set_value`, and `desktop_focus` pass `session_id` or `sessionId`. An omitted MCP session is nil on the tool call, and the service uses `default`. The rest of the lookup path is in [Ref lookup](ref-lookup.md).

## Verify

`verifyState` calls `try? resolveLocator` with the same session rule. A nil locator and any throw from `resolveLocator` share one result. When `expectedValue` and `expectedRole` are both nil, the outcome is `confirmed`, the message is `Target element '<refId>' confirmed absent from session.`, and `verifiedState` status is `absent`. When `expectedValue` or `expectedRole` is set, the outcome is `notCompleted`, the message is `Target locator '<refId>' not found in session '<activeSession>'.`, and the status is `locator_not_found`. `corridor verify` and `desktop_verify_state` call `verifyState`.

## A missing session file

`readSessionRecord` throws `ReferenceStoreError.sessionNotFound` when `lstat` fails on `session-<sessionId>.json`. The id on that error is the file name with `.json` removed, so a missing `session-default.json` reports session `session-default`. `resolveLocator` catches `sessionNotFound` and `locatorNotFound` and throws `elementNotFound` with the ref. Click, set-value, focus, MCP type, and `DesktopService.type` report `ELEMENT_NOT_FOUND` for a missing session file. The direct `getLocator` in `corridor type` lets that `ReferenceStoreError` reach the command catch, which maps it with `ServiceError.from(refStoreError:)`. The description is:

`SESSION_NOT_FOUND: Session '<sessionId>' not found. Next: capture a snapshot in that session, then retry.`

An id that fails `validateSessionId` throws `ReferenceStoreError.invalidSessionId` before the file is read. The service error is `INVALID_SESSION_ID`.

See [Ref lookup](ref-lookup.md), [Missing targets](not-found.md), [Session files](session-file.md), and [Locator id format](ref-format.md).
