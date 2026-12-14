# Driver calls

People read **LaconIQ Corridor**.

`DesktopService` in `Sources/LaconiqCore/Service/DesktopService.swift` stores the accessibility driver on `driver`, a `PlatformAccessibilityDriver`. A direct call is a method call written on `driver` inside that method. This page lists those methods, then says where click, set-value, type, press, and focus stand relative to an approval ticket.

The five names are the mutating operations on `DesktopServiceConfiguration` in `Sources/LaconiqCore/Service/ServiceTypes.swift`. The methods are `click`, `setValue`, `type`, `press`, and `focus`. The ticket action strings are `click`, `set-value`, `type`, `press`, and `focus`.

## Approval before the mutating driver call

`requireApprovalForMutations` is the gate in each of the five methods.

`DesktopServiceConfiguration.default` and the initializer default set the flag to false. `DesktopServiceConfiguration.agentPilot` sets it to true. Three construction sites pass true:

- the MCP branch of `Sources/laconiq-corridor/main.swift`
- `MCPServer.init(driver:)` in `Sources/laconiq-corridor/MCPServer.swift`
- `CLIRunner.execute` in `Sources/LaconiqCore/CLI/CLIRunner.swift`

With the flag true, a method that reaches its approval branch creates a ticket and returns `.approvalRequired` before its `perform*` call. That return ends the method. The method does not block. `performClick`, `performSetValue`, `performFocus`, `performType`, and `performPress` for that ticket run later, in `executeTicket`, after `approvalStore.consumeTicket` has accepted the ticket.

`consumeTicket` in `Sources/LaconiqCore/Persistence/ApprovalStore.swift` continues when the status is `approved` and the ticket is inside its expiry. Status `pending` throws `ticketNotApproved`. Status `consumed`, `expired`, `rejected`, or `invalidated` throws its own error. An `approved` ticket past its expiry is stored as `expired` and thrown. A target-digest mismatch is stored as `invalidated` and thrown.

With the flag false, the same five methods call the matching `perform*` method in that invocation. They create no ticket.

| Action | Method | Driver calls before the ticket return | Mutating call after an approved ticket is consumed |
| --- | --- | --- | --- |
| click | `click` | none | `driver.performClick(locator:)` |
| set-value | `setValue` | none | `driver.performSetValue(locator:value:)` |
| focus | `focus` | none | `driver.performFocus(locator:)` |
| type | `type` | none | `driver.performType(locator:text:options:)` |
| press | `press` | `driver.resolveApplication(query:)`, and `driver.listWindows()` through `listWindows()` when `windowId` is non-empty | `driver.performPress(combo:targetApp:targetWindow:)` |

`click`, `setValue`, and `focus` check takeover and load the ref from the reference store, then hit the ticket return with `driver` untouched.

`type` checks `allowPhysicalKeyboard` before that return. A false value throws `pilotKeyboardDisabled` for action `type`, before a ticket and before any call on `driver`. With typing allowed, `type` also reaches the ticket return with `driver` untouched.

`press` parses the combo first. A destructive combo throws `destructiveShortcutBlocked`. An empty `app` throws `missingArgument`. Typing off throws `pilotKeyboardDisabled` for action `press`. Those three stops happen before any call on `driver`. After they pass, `press` calls `driver.resolveApplication(query:)`. A `DriverError` from that call becomes a `ServiceError` and ends the method before a ticket. A non-empty `windowId` then calls `listWindows()`, which calls `driver.listWindows()`. A `DriverError` there follows the same path. A window id that matches no window for that process throws `windowNotFound`. The ticket return comes after those calls. `driver.performPress` stays on the later branch.

On the flag-false branch, `click`, `setValue`, `focus`, and `type` call `verifyLiveTargetOrThrow` immediately before the matching `perform*` call. That helper calls `driver.verifyElement(locator:)`. `press` has no live-element check on that branch.

## `executeTicket`

`executeTicket(ticketId:expectedAction:expectedRefId:expectedArguments:sessionId:callerId:spaceId:)` is the method that calls `driver` for a stored ticket.

When any of `expectedAction`, `expectedRefId`, `sessionId`, `callerId`, `spaceId`, or `expectedArguments` is present, the method loads the ticket and calls `assertSessionNotUnderTakeover` before it consumes the ticket. A missing ticket throws `ticketNotFound`. A mismatch throws before the consume: action and ref when those expected values are present, session when the passed session is non-nil, caller and space when both the passed value and the stored value are non-nil, and the arguments digest when expected arguments are present and the stored digest is non-empty. Those checks call no method on `driver`.

`consumeTicket` runs next. After it returns, the method checks the target digest and the arguments digest again. A mismatch invalidates the ticket and throws, still before a call on `driver`.

For an action other than `press`, the next call is `driver.verifyElement(locator:)`. A driver error or a failed verification invalidates the ticket and throws, before `perform*`.

The action switch then calls:

- `click` calls `driver.performClick(locator:)`.
- `set-value` calls `driver.performSetValue(locator:value:)`. The value is `metadata["value"]`, or an empty string when that key is absent.
- `focus` calls `driver.performFocus(locator:)`.
- `type` throws `pilotKeyboardDisabled` when `allowPhysicalKeyboard` is false. That throw sits after `driver.verifyElement` and after the ticket is consumed. With typing allowed, it calls `driver.performType(locator:text:options:)`. The text is `metadata["text"]`, or an empty string when that key is absent. `clearExisting` is true when `metadata["clearExisting"]` is the string `true`.
- `press` skips `driver.verifyElement`. Typing off throws `pilotKeyboardDisabled`. A destructive combo throws `destructiveShortcutBlocked`. A locator `windowId` then calls `driver.listWindows()` with `try?`. A failure there leaves the window nil, and the case still calls `driver.performPress(combo:targetApp:targetWindow:)`. The application on that call is a `ResolvedApp` built from the locator pid, bundle id, and process start time, with name `""`.

Any other action string throws `unsupportedOperation` with the reason `Action '<action>' cannot be resumed from an approval ticket.`

## Every method that calls the driver

### `status(promptIfNeeded:)`

Calls `driver.checkPermissions(promptIfNeeded:)`.

### `permissions(promptIfNeeded:)`

Calls `driver.checkPermissions(promptIfNeeded:)`.

### `listApplications()`

Calls `driver.listApplications()`.

### `listWindows()`

Calls `driver.listWindows()`.

### `snapshot(app:options:sessionId:)`

Calls `driver.resolveApplication(query:)`, then `driver.captureSnapshot(app:options:)`.

### `click(refId:headed:sessionId:)`

The approval branch returns before any call on `driver`. The other branch calls `verifyLiveTargetOrThrow`, then `driver.performClick(locator:)`. The ticket action is `click`. The arguments are `refId` and `headed`.

### `setValue(refId:value:sessionId:)`

The approval branch returns before any call on `driver`. The other branch calls `verifyLiveTargetOrThrow`, then `driver.performSetValue(locator:value:)`. The ticket action is `set-value`. The arguments are `refId` and `value`.

### `focus(refId:sessionId:)`

The approval branch returns before any call on `driver`. The other branch calls `verifyLiveTargetOrThrow`, then `driver.performFocus(locator:)`. The ticket action is `focus`. The argument is `refId`.

### `type(refId:text:options:sessionId:)`

The approval branch returns before any call on `driver` when typing is allowed. The other branch calls `verifyLiveTargetOrThrow`, then `driver.performType(locator:text:options:)`. The ticket action is `type`. The arguments are `refId`, `text`, and `clearExisting`.

### `press(combo:app:windowId:sessionId:)`

Calls `driver.resolveApplication(query:)` before the approval branch returns. A non-empty `windowId` also reaches `driver.listWindows()` through `listWindows()` before that return. The other branch calls `driver.performPress(combo:targetApp:targetWindow:)`. The ticket action is `press`. The arguments are `combo`, `app`, and `windowId`. The locator stored on that ticket is synthetic: its ref id is `@press:<pid>` and its role is `AXApplication`.

### `executeTicket(...)`

Calls `driver.verifyElement(locator:)` for every consumed action except `press`, then one of `driver.performClick`, `driver.performSetValue`, `driver.performFocus`, `driver.performType`, or `driver.performPress`. The `press` case also calls `driver.listWindows()` with `try?` when the locator has a window id. A failure leaves the window nil and `performPress` still runs.

### `verifyLiveTargetOrThrow(locator:)`

Private. Calls `driver.verifyElement(locator:)`. `click`, `setValue`, `focus`, and `type` call it on the branch where `requireApprovalForMutations` is false.

### `verifyState(refId:expectedRole:expectedValue:expectedDesc:sessionId:)`

Calls `driver.verifyElement(locator:)` when the session still holds the ref. A missing ref returns a `StateVerificationResult` with no call on `driver`.

### `selfHealLocator(locator:sessionId:)`

Calls `driver.verifyElement(locator:)`. When that check fails and the locator has a `windowId`, it calls `driver.resolveApplication(query:)`, `driver.captureSnapshot(app:options:)`, and `driver.verifyElement(locator:)` on the single healed candidate.

## Writes that are not calls

`init` and the `configuration` `didSet` assign `driver.allowPhysicalKeyboard`. Those lines write a property on the driver. They call no method on it.

Short overloads on `DesktopServiceProtocol` in `ServiceTypes.swift` — `click(refId:)`, `setValue(refId:value:)`, `focus(refId:)`, `type(refId:text:)`, `press(combo:app:)`, and `executeTicket(ticketId:)` — forward to the methods above. They call no driver method themselves.

## Methods that leave the driver alone

These methods call no method on `driver`:

- `approveTicket`, `rejectTicket`, `getTicket`, and `listTickets` talk to `approvalStore`.
- `resolveLocator` reads the reference store. `createApprovalTicket` writes the approval store, then calls `referenceStore.extendLocatorLifetime` with `try?`, so a failure is ignored. The comment above that call says press targets are synthetic and are not stored as element refs. The call still runs for a `press` ticket.
- `extractArgumentsDictionary` and `parseKeyComboSafe` stay in memory. `parseKeyComboSafe` calls `KeyCombo.parse`.
- `diffSnapshots` and `queryElements` read the snapshot values they were given.
- `assertSessionNotUnderTakeover`, `initiateTakeover`, `releaseTakeover`, and `getSessionControlStatus` talk to `sessionLockManager`.

`click`, `setValue`, `focus`, `type`, and `press` call `assertSessionNotUnderTakeover` first. A session whose `controlState` is `humanTakeover` throws `humanTakeoverActive` and ends the method before a ticket and before a call on `driver`. `executeTicket` makes that same check before `consumeTicket` when it received an expected action, an expected ref, a session id, a caller id, a space id, or expected arguments.
