# Locator id format

People read **LaconIQ Corridor**.

A locator id is `@`, then a session prefix, then `:e`, then an element number. The session prefix is the snapshot id. The element number is the place of that element in the walk, and the first numbered element is `e1`.

`@s4321_999_1:e1` is the first element of a Mac snapshot whose process id is 4321, whose time field is 999, and whose capture count is 1. `@s1:e2` is the second element of the first mock snapshot.

## Session prefix

`MacOSAccessibilityDriver.captureSnapshot` builds the prefix before the walk:

`s` + the process id of this process + `_` + the low 16 bits of the current Unix time in seconds + `_` + a capture count.

The process id is `ProcessInfo.processInfo.processIdentifier`. The time field is `Int(Date().timeIntervalSince1970) & 0xFFFF`, an integer from 0 through 65535, with no leading zeros. Two captures in the same second share that field. The capture count is `snapshotCounter` on that driver instance. It starts at 1 and increases by 1 at the start of every capture, including a capture that later throws.

`corridor snapshot` and a Mac MCP snapshot use this driver. The prefix they publish is the snapshot id on the result.

`MockAccessibilityDriver.captureSnapshot` builds the prefix as `s` plus `activeSnapshotIndex`. That index starts at 1 and increases by 1 at the start of every capture. `reset()` sets it back to 1. `--mock` uses this driver, so the first snapshot id is `s1` and the next is `s2`.

`AccessibilityBridge.captureSnapshot` builds a separate prefix and hands it to the same Mac walk. That prefix is `s` plus the first eight characters of a new UUID string, written in lowercase.

## Element number

The number is a decimal integer with no leading zeros. The letter `e` is written directly against it.

On a Mac, `AXElementReader.walkElement` keeps one counter for the capture. The counter starts at 0. The walk visits a parent, then each accessibility child from first to last, then that child's descendants. When an element is numbered, the counter increases by 1 and the id is `@`, the session prefix, `:e`, and that new value.

The walk starts at the application element, so `e1` is that application. When the capture names a window and that window is found, the walk starts at the window and `e1` is that window. A named window that is missing throws, and the capture builds no locator id.

An element is numbered when its depth is within the depth cap and the counter is still below the element cap. Depth is 0 at the root. The depth cap is the snapshot `maxDepth`, clamped from 1 through 50. The default depth is 12. The default element cap is 1000. An element whose depth is greater than the cap gets no number. Children are visited only while the parent depth is still below the cap, so the element at the cap is numbered and its children stay unvisited. The element that brings the counter up to the element cap is numbered. Later elements in the walk stay unnumbered.

Path indices on the locator can start again at a window. The element number keeps increasing through that window.

The same string is stored on `ElementLocator.refId`, in the live element map, and on the tree field `ref_id`.

With skeleton mode on, the walk can leave a numbered element out of the tree. After the number is assigned, an `AXGroup` or `AXGenericElement` is omitted when its depth is greater than 1, it has no actions, it has no remaining children, and its title and value are empty. The locator list from the capture still contains that id. A later `ref_id` in the tree can sit higher than the count of nodes you see.

The mock walk starts at the root of the first selected window and numbers only that window. `e1` is that root. A window filter with no match throws before any id is built. The mock walk applies `maxDepth`. Every element that passes the depth check receives a number. With skeleton mode on, it omits an `AXGroup` or `AXGenericElement` at depth greater than 1 when that node has no actions, no remaining children, and an empty title. The number is already assigned, and the locator list keeps it.

## Reading the prefix back

`ReferenceStore.extractSessionId` drops a leading `@` and keeps the text before the first `:`. That text is the session prefix. A lookup with no session id tries a session file of that name when the prefix is a valid session id: non-empty, at most 64 characters, and only letters, digits, `-`, and `_`. The Mac prefix and the mock prefix meet that rule.

The capture stores locators under the session id the caller passed. An omitted session id is `default`. The stored key is the full locator id, prefix and element number together.

On a Mac, `RefRegistry.resolve` looks up the full id. A caller value with no `@` and no `:` is joined to the active snapshot as `@`, the session prefix, `:`, and that value. While the active prefix is `s1`, `e4` is looked up as `@s1:e4`. The next snapshot in that process replaces the live map.

## Press

When press requires an approval ticket, `DesktopService` builds `@press:` plus the target application's process id. That id has no session prefix from a snapshot and no element number. It binds the ticket to that key combination.
