# Snapshot child order

People read **LaconIQ Corridor**.

On macOS, a snapshot visits children in the order of each element's `kAXChildrenAttribute` array. The walk is depth-first. The current element is recorded first. The loop then enters index 0 and finishes that child's descendants before index 1. It repeats that for each later index until the array ends or the element budget breaks the loop.

## Where the order is fixed

`AXElementReader.walkElement` in `Sources/LaconiqMacOS/AXElementReader.swift` is the walk. `AXElementReader.captureSnapshot` calls it once, at depth 0, with path `[]`. `MacOSAccessibilityDriver.captureSnapshot` calls that reader and returns the tree and the locator array from it. `DesktopService.snapshot` saves those locators and can attach a diff. It leaves `tree.children` in the order the reader appended.

`corridor snapshot` and `desktop_snapshot` both reach `DesktopService.snapshot`. They share this order.

The root is the application element from `AXUIElementCreateApplication`. When `targetWindowId` is set, `findWindowElement` scans `kAXWindowsAttribute` from the start of that array and returns the first window whose `getWindowIdentifier` equals the requested id. That window becomes the root, and `currentWindowId` is that id. A missing window throws `windowNotFound` and visits no children. The windows array is used for that selection. Sibling order during the walk is `kAXChildrenAttribute`.

Before the root call, the reader sets a 2 second accessibility messaging timeout on the application element and sets `AXEnhancedUserInterface` and `AXManualAccessibility`. The child loop then follows each children array it copies after that.

## Parent, then index 0, then that subtree

A call that passes the depth and element-count guards reads the node's own attributes, increments `counter`, and assigns `@<snapshotId>:e<counter>`. It appends the locator before any child call. The root is `e1` when the counter moves from 0 to 1.

Children are copied when `counter` is still below `maxElements` and `depth` is still below `maxDepth`. `copyAttribute` returns the `kAXChildrenAttribute` value when `AXUIElementCopyAttributeValue` succeeds and the value casts to `[AXUIElement]`. The loop is:

```swift
for (idx, child) in children.enumerated() {
```

`idx` is the offset in that array. The loop enters 0, then 1, then each later offset through the last one. `walkElement` for that child returns before the loop takes the next offset. A returned node is appended to `childNodes`, so `UIElementNode.children` lists kept children in the order they were entered.

A failed copy, a value that does not cast to `[AXUIElement]`, or an empty array leaves `children` empty. The parent call then returns, and the enclosing loop moves to the next sibling.

For a parent P whose children array is `[A, B]`, with A’s array `[A0, A1]` and B’s array `[B0]`, the visit order is:

1. P, ref `e1`
2. A, ref `e2`, index 0
3. A0, ref `e3`, index 0 under A
4. A1, ref `e4`, index 1 under A
5. B, ref `e5`, index 1 under P
6. B0, ref `e6`, index 0 under B

Those names illustrate the loop. The indexes are the attribute offsets.

## The path written on that visit

The path stored on a node is the path the call was given. A child path is chosen in the same loop, before the child call.

When the current role is `AXWindow` and `currentWindowId` is nil, the child path is `[idx]`. The window node keeps the path it was entered with. Its `rootKind` stays `application`. The child call receives the window id, so descendants of that window are entered with `currentWindowId` set. Their `rootKind` is `window`.

For every other node, the child path is the parent path with `idx` appended. A window entered with `currentWindowId` already set appends `idx` on its children.

With P as the application, path `[]`, and A as an `AXWindow` discovered on this walk:

- A is visited second, path `[0]`, `rootKind` `application`
- A0 is visited third, path `[0]`
- A1 is visited fourth, path `[1]`
- B is visited fifth, path `[1]`

A window-scoped capture starts on the requested window with `currentWindowId` already set and path `[]`. That window is `e1`. Each of its child paths is `[]` with `idx` appended, so the first child is `[0]`. The application element's other children are outside this walk.

A child that returns nil is left out of `childNodes`. Later siblings keep their own attribute indexes. If A is omitted and B is kept, B’s path is still `[1]`, and the parent's `children` array is `[B, ...]`.

The same integers are what a later lookup walks. See [Element path](element-path.md).

## When a later index is skipped

Depth and the element budget are counted in [Snapshot child walk](children.md). A depth limit or a full element budget ends a branch. The loop keeps array order up to that stop.

A node at `maxDepth` passes `depth <= maxDepth`, so it is recorded. The children copy runs when `depth < maxDepth`, so this node returns with an empty `children` array and no child of it has been entered. The parent called it while the parent's depth was still below the limit, and after the return the parent loop continues at the next index. In the example, A1 at the depth limit is visited, and B is visited after A1 returns.

The sibling loop checks `counter >= maxElements` before it enters that index. Indexes are entered from 0 upward while the counter is below the budget. When the counter has reached `maxElements`, the loop returns to the caller. The node that raised the counter to the budget is already recorded. Its children copy runs while the counter is below the budget, so that node is returned with an empty `children` array unless the skeleton check below turns the return into nil.

With `skeleton` set, an `AXGroup` or `AXGenericElement` can return nil after its child loop. That requires depth greater than 1, no actions, no kept children, and an empty title and value. The counter and the locator already include that node. Counted descendants that also returned nil are in the locator list before the next sibling. The parent's `children` array continues with the next kept sibling, still at its attribute index. With parent path `[]`, a dropped index 0 leaves the kept index 1 at path `[1]`. The locator list still contains the dropped node ahead of that sibling.

## What stays in that order

`SnapshotResult.tree` uses those `children` arrays. `element_count` is the counter, so it includes a skeleton-dropped node. The `locators` array from the reader is the same preorder as the refs, including a dropped node.

`ReferenceStore.save` copies locators into a dictionary keyed by `refId`. The visit sequence is the tree and the locator array from the capture.

`JSONEncoder` on the CLI uses `sortedKeys`, which sorts object keys. `children` stays a JSON array in append order. `desktop_snapshot` encodes the snapshot with `JSONEncoder` and then `JSONSerialization`. That array order is the visit order of the kept nodes.

`DesktopService.diffSnapshots` walks an existing tree with `node.children.enumerated()`. Child 0 in the tree is still the first kept child from this walk.

## Mock and other platforms

`MockAccessibilityDriver.captureSnapshot` walks one window root: the first window in `targetApp.windows`, or the first window whose id matches `targetWindowId`. Its loop is `for (idx, child) in node.children.enumerated()`, parent before children, and the child path is `path + [idx]`. The fixture array supplies that order.

`UnverifiedAccessibilityDriver.captureSnapshot`, used on systems other than macOS, throws `unverifiedPlatform` before any child loop.
