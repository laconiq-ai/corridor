# Action bridge

People read **LaconIQ Corridor**.

`ActionBridge` is a public final class in `Sources/LaconiqMacOS/ActionBridge.swift`. The file is the `LaconiqMacOS` library target in `Package.swift`. The whole file is wrapped in `#if os(macOS)`. The executable target `laconiq-corridor` depends on `LaconiqMacOS` when the platform is macOS.

## Methods on `ActionBridge`

The class has a private initializer and five public instance methods. Each instance method returns `Result<String, ActionError>`. `ActionError` is the public enum in the same file.

`init()` is private. The stored property `public static let shared = ActionBridge()` calls it. No Swift file reads `shared`.

`click(refId:headed:)` is declared as `public func click(refId: String, headed: Bool = false)`. `headed` defaults to `false`. The body never reads `headed`. This method has no caller.

`setValue(refId:value:)` is declared as `public func setValue(refId: String, value: String)`. This method has no caller.

`type(refId:text:)` is declared as `public func type(refId: String, text: String)`. This method has no caller. The body sets `kAXFocusedAttribute` on the resolved element and does not call `focus`.

`press(keyCombo:)` is declared as `public func press(keyCombo: String)`. This method has no caller.

`focus(refId:)` is declared as `public func focus(refId: String)`. This method has no caller.

The five instance methods do not call one another.

## Call sites in this tree

A search of this tree finds the Swift identifier `ActionBridge` only in `Sources/LaconiqMacOS/ActionBridge.swift`. The expression `ActionBridge()` on `shared` is the one call, and it calls `init()`.

`DesktopService` in `Sources/LaconiqCore/Service/DesktopService.swift` declares separate methods with the same five names. Those methods call the driver:

- `click(refId:headed:sessionId:)` calls `driver.performClick(locator:)`
- `setValue(refId:value:sessionId:)` calls `driver.performSetValue(locator:value:)`
- `focus(refId:sessionId:)` calls `driver.performFocus(locator:)`
- `type(refId:text:options:sessionId:)` calls `driver.performType(locator:text:options:)`
- `press(combo:app:windowId:sessionId:)` calls `driver.performPress(combo:targetApp:targetWindow:)`

Pages under `docs/` that name `ActionBridge` describe the type. They are not call sites.
