# How list-windows chooses windows

LaconIQ Corridor handles `corridor list-windows` in `CLIRunner`. The command calls `DesktopService.listWindows()`, and that method returns the windows from the active driver.

On a Mac, without `--mock`, the driver is `MacOSAccessibilityDriver`. Its `listWindows()` calls `AppResolver.listWindows()`.

`AppResolver.listWindows()` reads the Quartz window list with `CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)`. `.optionOnScreenOnly` keeps windows that are on screen. `.excludeDesktopElements` leaves desktop elements out of the list Quartz returns. `kCGNullWindowID` asks for every window in that list. When the copy is not an array of dictionaries, LaconIQ Corridor returns no windows.

A dictionary stays only when every one of these fields is present:

- `kCGWindowLayer` is an `Int` equal to `0`
- `kCGWindowOwnerPID` is an `Int32`
- `kCGWindowOwnerName` is a `String`
- `kCGWindowBounds` is a dictionary
- `kCGWindowNumber` is an `Int`

Layer `0` is the ordinary application window layer. A window on any other layer is skipped. A window whose layer is missing, or whose layer is not an integer, is skipped.

The bounds dictionary supplies `X`, `Y`, `Width`, and `Height` as `Double` values. A missing key is read as `0`. Those four numbers become a `CGRect`. Quartz window bounds are in points. `AppResolver` keeps the window when the width is at least 10 points and the height is at least 10 points. The check is `rect.width < 10 || rect.height < 10`. A window that is exactly 10 points wide and 10 points tall stays. A window thinner than 10 points, or shorter than 10 points, is left out. A missing width or height becomes `0` and fails that same check.

Windows that pass are returned in the order Quartz listed them.

The title, the accessibility probe, and `isFocused` are filled in after a window has passed the checks above. `isFocused` is stored as `false`. An empty Quartz window name can be filled from the first non-empty accessibility window title, then from the owner name. Those fields record the window. They do not decide whether it is included.

`--mock` selects `MockAccessibilityDriver`. Its `listWindows()` appends every window stored on the in-memory apps, with the layer and the size left as stored.

On a build that is not macOS, and without `--mock`, the driver is `UnverifiedAccessibilityDriver`. `listWindows()` throws `DriverError.unverifiedPlatform`.

The MCP tool `desktop_list_windows` calls the same `DesktopService.listWindows()`, so it uses the same driver rules.
