# Dropped ref

People read **LaconIQ Corridor**.

A node the skeleton walk leaves out of the snapshot tree still has a locator. A later click resolves that locator from the session that stored the snapshot.

## The node that leaves the tree

`walkElement` in `Sources/LaconiqMacOS/AXElementReader.swift` returns nil after its child loop when `skeleton` is true and all of the following are true:

- `depth` is greater than 1.
- `actions` is empty. Those names come from `copyActionNames`.
- The kept `childNodes` array is empty. A child that returned nil is already absent from that array.
- `title` is nil or empty.
- `valueStr` is nil or empty.
- `role` is `AXGroup` or `AXGenericElement`.

The parent appends a child when `walkElement` returns a node. A nil return is absent from `childNodes`, and absent from the parent's `children`. `SnapshotResult.tree` is those arrays. The visit has already incremented the counter, so `element_count` includes the omitted node.

How the flag is set, and the depth 0 and depth 1 nodes that stay, are in [Snapshot skeleton](skeleton.md).

## The locator is written on that visit

Before the nil return, the visit:

1. Increments `counter`.
2. Sets `refId` to `@`, the snapshot id, `:e`, and that counter.
3. Stores the live `AXUIElement` at `elementMap[refId]`.
4. Appends an `ElementLocator` whose `pathIndices` are the path for this visit. Each integer is a child index in the accessibility children array.

The nil return leaves the locator in the `locators` array and leaves the element in `elementMap`.

`MacOSAccessibilityDriver.captureSnapshot` copies every locator in that array into `activeLocators`. It then calls `RefRegistry.registerSnapshot` with the whole `elementMap`, so the omitted ref is in the live map.

`DesktopService.snapshot` passes `captureResult.locators` to `ReferenceStore.save`. `save` stores each one on the session record at `locators[refId]`. That write uses the locator array from the capture.

`SnapshotResult` has `snapshot_id`, `app`, `pid`, `element_count`, `tree`, and an optional `diff`. `corridor snapshot` prints that value. `desktop_snapshot` returns it as `data`. The omitted node has no `ref_id` inside `tree`. The session record has the locator at the ref from this visit.

A descendant omitted on its own visit is already in `locators` before the parent returns. [Snapshot walk order](walk-order.md) describes that preorder.

## The click loads the session locator

`corridor click` and `desktop_click` call `DesktopService.click`. `click` calls `resolveLocator`, and `resolveLocator` calls `ReferenceStore.getLocator(refId:sessionId:)`.

Pass the ref from the session record. The session id is the id on the click. When the click leaves the session unset, the id is `defaultSessionId`, which is `default`. The snapshot saved into the session it was given, or into `default` when the snapshot left the session unset. With a session id, `getLocator` reads `session.locators[refId]`. A locator that is present and still inside `expiresAt` comes back with the `pathIndices` from the visit. A missing key raises `ServiceError.elementNotFound`.

`CLIRunner` and `Sources/laconiq-corridor/main.swift` build `DesktopService` with `requireApprovalForMutations: true`. `click` then creates a ticket from the loaded locator. `ApprovalStore.createTicket` sets the ticket `refId` to that locator's `refId` and stores the locator on the ticket. `createApprovalTicket` also calls `extendLocatorLifetime` so the session copy lasts until the ticket's `expiresAt`. The press runs later in `executeTicket`, which calls `verifyElement` and `performClick` with `consumedTicket.locator`.

`DesktopServiceConfiguration.default` sets `requireApprovalForMutations` to false. On that configuration, `click` calls `verifyLiveTargetOrThrow` and `performClick` with the locator from `resolveLocator` on the same call.

A session in `human_takeover` stops in `assertSessionNotUnderTakeover` before `resolveLocator`.

## The macOS press walks the live path

`MacOSAccessibilityDriver.performClick` calls `verifyElement`, then `RefRegistry.resolve(refId:)`.

`verifyElement` follows `locator.pathIndices` on the live accessibility tree. `rootKind` `.window` starts at the window whose id equals `locator.windowId`. `rootKind` `.application` starts at the application element. Each step copies `kAXChildrenAttribute` and selects the stored index. The index is the one recorded on the visit, including a visit that returned nil afterward. The element at the end of the path is checked for role, subrole, identifier, and title hash.

A match calls `RefRegistry.registerLiveElement`. `resolve` then returns `elementMap[refId]`. The snapshot registration stored this ref, and the match stores the element the live walk reached.

`AXActionExecutor.performClick` performs `AXPress` on that element. When `AXPress` fails, it performs `AXConfirm`. A success returns `confirmed` with `targetRefId` set to the locator ref. When both actions fail, it throws `DriverError.unsupportedInputMode`. The reason includes the ref, `locator.role`, and both AX error codes.

The visit that returned nil had an empty action-name list. The executor performs `AXPress` and `AXConfirm` on the resolved element.

## The mock walk

`MockAccessibilityDriver.captureSnapshot` appends the locator and sets `activeLocators[refId]` before its skeleton check. It returns nil for an `AXGroup` or `AXGenericElement` when `options.skeleton` is true, `depth` is greater than 1, `node.actions` is empty, the kept children are empty, and the fixture `title` is nil or empty. The fixture `value` is unread in that check. The macOS check requires an empty value as well, so a macOS node with a value stays in the tree.

`verifyElement` and `performClick` call `findNode`. `findNode` follows `pathIndices` through `MockElementNode.children` on the fixture window. The nil return leaves the node out of the `UIElementNode` tree. The fixture still has that child at the stored index. When `findNode` returns the node, `performClick` returns `confirmed` for that ref.

`DesktopService.snapshot` saves this locator list through the same `ReferenceStore.save`, so `resolveLocator` loads it.

## Other systems

On any system other than macOS, `UnverifiedAccessibilityDriver.captureSnapshot` throws `DriverError.unverifiedPlatform`. That capture throws with no tree and no locator list.

## What still applies to the stored locator

`ReferenceStore.save` removes locators whose `expiresAt` has passed, then keeps at most 500, dropping the oldest `createdAt` first. A click that loads a locator still runs the live checks in `verifyElement`: expiry, process, window, path, role, subrole, identifier, and title hash. The approval retry runs those checks on the locator stored on the ticket.

See [Click](click.md), [Element references](references.md), [Element path](element-path.md), [Expired locators](expired-locators.md), [Snapshot skeleton](skeleton.md), and [Snapshot walk order](walk-order.md).
