# Snapshot element frame

People read **LaconIQ Corridor**.

On macOS, a snapshot element stores its frame as `bounds` on `UIElementNode`. `AXElementReader.walkElement` builds that rectangle from `kAXPositionAttribute` and `kAXSizeAttribute`. Both reads have to succeed. When either read fails, `bounds` stays nil.

```mermaid
flowchart TD
  walk[Walk one element] --> flag{includeBounds is true}
  flag -->|no| missing[Store bounds as nil]
  flag -->|yes| pos{Position reads as a point}
  pos -->|no| missing
  pos -->|yes| size{Size reads as a size}
  size -->|no| missing
  size -->|yes| stored[Store x y width height]
```

## The walk

`MacOSAccessibilityDriver.captureSnapshot` in `Sources/LaconiqMacOS/MacOSAccessibilityDriver.swift` calls `AXElementReader.captureSnapshot` with the caller's `SnapshotOptions`. `corridor snapshot` and `desktop_snapshot` reach that driver through `DesktopService.snapshot`. `AccessibilityBridge.captureSnapshot` calls the same reader with `includeBounds` set to true.

`walkElement` in `Sources/LaconiqMacOS/AXElementReader.swift` sets `bounds` to nil, then reads geometry only when `includeBounds` is true.

`SnapshotOptions.includeBounds` defaults to true in `Sources/LaconiqCore/Driver/DriverTypes.swift`. `corridor snapshot` and `desktop_snapshot` leave that argument off the initializer, so they use the default. With the flag false, the walk leaves `kAXPositionAttribute` and `kAXSizeAttribute` unread and keeps `bounds` nil.

## Position and size

With `includeBounds` true, `walkElement` calls `getPosition`. `getSize` runs only when `getPosition` returns a point.

`getPosition` copies `kAXPositionAttribute` with `AXUIElementCopyAttributeValue`. It returns a `CGPoint` when the copy is `.success`, the value is non-nil, `CFGetTypeID` matches `AXValueGetTypeID()`, and `AXValueGetValue` reads the value as `.cgPoint`. Every other result returns nil.

`getSize` copies `kAXSizeAttribute` with the same success, non-nil, and `AXValue` type checks. It returns a `CGSize` when `AXValueGetValue` reads the value as `.cgSize`. Every other result returns nil.

When both return, the node stores a `WindowBounds`:

- `x` is `Double(pos.x)`
- `y` is `Double(pos.y)`
- `width` is `Double(size.width)`
- `height` is `Double(size.height)`

`WindowBounds` in `Sources/LaconiqCore/Models/UIModels.swift` holds those four `Double` fields. A zero point or a zero size is kept when that read succeeds. The element's JSON name for the rectangle is `bounds`. The four numbers are `x`, `y`, `width`, and `height`.

A secure field uses this same rule. Masking writes `[PROTECTED_SECURE_FIELD]` into `value` and still copies position and size when `includeBounds` is true.

## When either is missing

A nil from `getPosition` ends the check before `getSize`. `bounds` stays nil.

A point from `getPosition` with a nil from `getSize` also leaves `bounds` nil. That point is discarded.

The element is still returned. `walkElement` passes the nil into `UIElementNode` and still assigns the ref id. `UIElementNode` has no custom encoder, so a nil `bounds` is left out of the JSON. The element object has no `bounds` key.

`ElementLocator` has no position, size, or bounds field. `DesktopService.snapshot` saves those locators in the session and returns the tree on `SnapshotResult`. The rectangle is `bounds` on that tree. When either read fails, that `bounds` is nil, and the saved locator has no rectangle.

## Other drivers

`MockAccessibilityDriver.toUINode` copies the fixture's `bounds` when `includeBounds` is true, and stores nil when the flag is false. The mock leaves `kAXPositionAttribute` and `kAXSizeAttribute` unread.

On any system other than macOS, `UnverifiedAccessibilityDriver.captureSnapshot` throws `DriverError.unverifiedPlatform` and stores no element.
