# Recorded actions

People read **LaconIQ Corridor**.

`recordedActions` is the list on `MockAccessibilityDriver`. Five methods on that class append one `RecordedAction` when the mock action succeeds. No Swift file reads the list.

## The list

[`MockAccessibilityDriver`](../Sources/LaconiqMock/MockAccessibilityDriver.swift) stores the entries:

```swift
public struct RecordedAction: Equatable, Sendable {
    public let action: String
    public let refId: String?
    public let payload: String?
}

public private(set) var recordedActions: [RecordedAction] = []
```

`RecordedAction` adopts `Equatable` and `Sendable`. A new `MockAccessibilityDriver()` starts from an empty array. The setter is private to the class. The getter is public. [`PlatformAccessibilityDriver`](../Sources/LaconiqCore/Driver/PlatformAccessibilityDriver.swift) has no such property.

`reset()` takes the driver's `NSLock` and calls `recordedActions.removeAll()`. That method is the only `reset()` in the Swift sources. Nothing calls it.

## Who appends

The only `append` calls sit in the five methods below. Each appends after its checks pass, then returns an [`ActionExecutionResult`](../Sources/LaconiqCore/Driver/DriverTypes.swift). A throw before the append leaves the array unchanged.

| method | `action` | `refId` | `payload` |
| --- | --- | --- | --- |
| `performClick` | `click` | `locator.refId` | nil |
| `performSetValue` | `set-value` | `locator.refId` | the `value` argument |
| `performFocus` | `focus` | `locator.refId` | nil |
| `performType` | `type` | `locator.refId` | the `text` argument |
| `performPress` | `press` | nil | `combo.key` |

`performClick`, `performSetValue`, `performFocus`, and `performType` call `verifyElement` before the lock. A failed verification throws `DriverError.targetVerificationFailed`. After the lock, a missing pid, or a path `findNode` cannot walk, throws `DriverError.elementNotFound`. The append runs only when `findNode` has returned the node.

`performClick` calls `node.onClick?()` and then appends. `performSetValue` assigns `node.value`, calls `node.onSetValue?(value)`, and then appends. No file assigns `onClick` or `onSetValue`. `performFocus` sets `node.isFocused` to true and then appends. `performType` sets `node.isFocused` to true, writes `node.value` from `text` (replacing it when `options.clearExisting` is true, otherwise appending `text` to the current value), and stores `text` on the record.

`performPress` throws `DriverError.destructiveShortcutBlocked` when `combo.isDestructive` is true, before the lock. After the lock, a pid missing from `apps` throws `DriverError.applicationNotFound`. A passing call appends and leaves the mock apps, windows, and elements as they were. `targetWindow` is unread. [Mock press](mock-press.md) describes the key stored in `payload`.

The append and `removeAll()` both run while that `NSLock` is held.

## Who calls the methods that append

[`DesktopService`](../Sources/LaconiqCore/Service/DesktopService.swift) is the only type that calls `performClick`, `performSetValue`, `performFocus`, `performType`, and `performPress`.

`click`, `setValue`, `focus`, `type`, and `press` reach the matching driver method when `requireApprovalForMutations` is false. Every `DesktopService(` in the tree passes `true`:

- [`main.swift`](../Sources/laconiq-corridor/main.swift), for `mcp` and `--mcp`
- [`CLIRunner`](../Sources/LaconiqCore/CLI/CLIRunner.swift), for every other command
- [`MCPServer.init(driver:)`](../Sources/laconiq-corridor/MCPServer.swift)

No file constructs `MCPServer`. The running `mcp` path is the `DesktopService` built in `main.swift`.

With the flag true, those five service methods store a ticket and return `approvalRequired`. The array stays as it was.

`DesktopServiceConfiguration` defaults the flag to false, and `DesktopServiceConfiguration.default` stores false. No call site passes that value into `DesktopService`.

`executeTicket` is the call that reaches the driver. After the ticket is consumed, it dispatches:

| ticket `action` | driver call |
| --- | --- |
| `click` | `performClick` |
| `set-value` | `performSetValue` with `metadata["value"]`, or `""` when the key is absent |
| `focus` | `performFocus` |
| `type` | `performType` with `metadata["text"]` (or `""`) and `TypeOptions(clearExisting:)` true only when `metadata["clearExisting"]` equals `"true"` |
| `press` | `performPress` |

For `click`, `set-value`, `focus`, and `type`, `executeTicket` calls `verifyElement` before the driver method. A failed check invalidates the ticket and skips the append. `type` and `press` throw `ServiceError.pilotKeyboardDisabled` when `allowPhysicalKeyboard` is false, before the driver call. `press` throws `ServiceError.destructiveShortcutBlocked` for a destructive combo, before the driver call.

`CLIRunner` calls `executeTicket` for `click`, `type`, `set-value`, and `press` when the command carries `--approval-ticket`. The `focus` command has no ticket argument. It always calls `service.focus`, which returns `approvalRequired` on this launch and never reaches `performFocus`.

`MCPServerEngine` calls `executeTicket` for `desktop_click`, `desktop_type`, `desktop_set_value`, `desktop_press`, and `desktop_focus` when the tool arguments include `approval_ticket` (or `approvalTicket`). That focus retry is the path that appends a `focus` record.

[`main.swift`](../Sources/laconiq-corridor/main.swift) constructs `MockAccessibilityDriver()` when one argument equals `--mock`, then stores the object as `PlatformAccessibilityDriver`. The MCP launch passes it to `DesktopService`. Every other command passes it to `CLIRunner`, which keeps it as `driverOverride` and passes that same object to `DesktopService`.

## Who reads the list

No Swift file reads `recordedActions`.

Inside `MockAccessibilityDriver` the name is the stored property, the `removeAll()` in `reset()`, and the five `append` calls. [The `--mock` page](mock.md) and [Mock press](mock-press.md) name the list. A read of the array does not appear in the Swift sources.

`DesktopService.driver`, the driver local in `main.swift`, and `CLIRunner.driverOverride` are all `PlatformAccessibilityDriver`. That protocol exposes the five `perform` methods. Nothing casts the value back to `MockAccessibilityDriver`.

Those callers read the `ActionExecutionResult` returned by the driver method. `executeTicket` returns that value. `CLIRunner` passes it to `printJSONEnvelope` as `data`. `MCPServerEngine` puts `toJSONObject` of that value in the tool object's `data`. The result type is `Codable`. The mock methods set `outcome` to `confirmed`, `action` to the same string stored on the record, `targetRefId` to the same ref or nil, and `message` to the sentence for that action. The remaining fields stay at the initializer defaults: `isRetryable` false, `sideEffectState` `"confirmed"`, `durationMs` `0`, and `metadata` empty.

Confirmed entries stay on that driver instance. The next process constructs a new `MockAccessibilityDriver()` and starts from an empty array.

See [--mock](mock.md) and [Mock press](mock-press.md).
