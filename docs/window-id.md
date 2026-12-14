# Window id

People read **LaconIQ Corridor**.

A locator stores the window id on `ElementLocator.windowId`. `target_digest` is the SHA-256 of a string whose second field is that stored value.

```mermaid
flowchart TD
  mac[Mac snapshot walk] --> field[ElementLocator.windowId]
  mock[Mock snapshot walk] --> field
  press[Press approval locator] --> field
  field --> saved[Session file and ticket locator]
  field --> canon["bundleId|windowId|path|role|subrole|identifier|titleHash"]
  canon --> hash[DigestEngine.sha256]
  hash --> names[targetDigest and target_digest]
```

## The field

`ElementLocator` in `Sources/LaconiqCore/Driver/DriverTypes.swift` declares `windowId` as `String?`. The initializer defaults it to nil. When `rootKind` is omitted, a non-nil `windowId` sets `rootKind` to `window`, and a nil `windowId` sets `rootKind` to `application`.

The coding key is `windowId`. Decoding uses `decodeIfPresent`, so a locator JSON object with no `windowId` key loads nil. `withExpiresAt` copies `windowId` onto the new locator.

The snapshot tree node is `UIElementNode`. That node carries `refId`, role, text, bounds, actions, and children. The window id for the same element is `windowId` on the `ElementLocator` that shares the `refId`.

## Who writes the field

### Mac snapshot

`AXElementReader.captureSnapshot` starts the walk at the application element with `currentWindowId` nil. When `SnapshotOptions.targetWindowId` is set and `findWindowElement` finds that id, the walk starts at that window and `currentWindowId` is the requested id.

`walkElement` copies `currentWindowId` into a local `windowId`. When the element's role is `AXWindow` and that local value is still nil, it replaces the local value with `getWindowIdentifier`.

`getWindowIdentifier` returns one of these strings:

- `w-` plus the `CGWindowID` from `AXUIElementGetWindow`, when that call is `.success` and the id is greater than 0
- `w-title-` plus the 16-hex title hash from `computeTitleHash`, when the window has a non-empty `kAXTitleAttribute` (`unknown` when that hash call returns nil)
- `w-default` in every remaining case

The locator is built with `windowId: windowId`. Children are walked with `currentWindowId` set to that same string, so a descendant keeps the window id already chosen. A nested `AXWindow` reached after a window id is set keeps the outer id, because the replacement runs only while the local id is nil.

An element reached before any window, including the application element, keeps nil.

`AppResolver.listWindows` sets `WindowInfo.id` to `w-` plus `kCGWindowNumber`. A snapshot locator stores `getWindowIdentifier`, or the requested `targetWindowId` when the walk starts at one window.

### Mock snapshot

`MockAccessibilityDriver.captureSnapshot` walks `primaryWindow.rootElement` and passes `primaryWindow.id` into every locator in that walk. The mock editor window id is `win_1`. The mock terminal window id is `win-1002-1`. The mock settings window id is `win-1003-1`.

### Press

When approval is required, `DesktopService.press` builds a synthetic locator. Its `windowId` is `targetWin?.id ?? windowId`.

A non-empty window argument is matched against `listWindows()` for the resolved pid. The stored value is that `WindowInfo.id`. A missing or empty window argument leaves `targetWin` nil, so the locator receives the argument as passed: nil when the argument was omitted, and `""` when the caller passed an empty string.

`canonicalTargetString` writes `windowId ?? ""`, so nil and `""` occupy the same empty field in the digest input.

## Where the field is saved

`DesktopService.snapshot` passes the locators to `ReferenceStore`. The session file is `session-<sessionId>.json`. `SessionRecord.locators` is a dictionary of `ElementLocator` values keyed by `refId`. Each saved locator encodes `windowId` under that key.

`ApprovalStore.createTicket` stores the locator on the ticket. The ticket file key is `locator`, and the window id is `locator.windowId`. The ticket file stores the digest hex as `targetDigest`.

`Fixtures/mock/approvals/ticket-mock-click-save-pending.json` stores `"windowId": "win_1"` on the locator.

A press ticket also copies the window argument into the arguments map as `windowId`, using `windowId ?? ""`, and `createTicket` copies that pair into `metadata`. `arguments_digest` hashes that map. `target_digest` hashes the locator string. The two digest inputs are described in [docs/digests.md](digests.md).

## target_digest includes the window id

`ElementLocator.canonicalTargetString` joins seven fields with `|`:

```text
bundleId|windowId|path|role|subrole|identifier|titleHash
```

`windowId` is the second field. Nil becomes an empty field. The six `|` separators stay. `path` is `pathIndices` joined with `/`.

`ApprovalTicket.computeTargetDigest` returns `DigestEngine.sha256` of that whole string: 64 lowercase hex characters. `createTicket` computes the digest from the locator, then calls `withExpiresAt`. The copy keeps `windowId`, so the locator written to the ticket still carries the window id that was hashed.

The ticket file stores the hex as `targetDigest`. The approval-required JSON from the CLI and from the MCP tool result writes that same hex as `targetDigest` and as `target_digest`. `RedactedTicketResponse` encodes it as `target_digest`.

The click-save fixture's canonical string is:

```text
com.laconiq.mock.editor|win_1|0/0|AXButton||btn_save|000000017c8c3f34
```

`win_1` is the second field. SHA-256 of that string is `bb41438f2ab8eb461d20fc4314077a3391481c691570be53cf340c9fa5412489`, which is the file's `targetDigest`.

`consumeTicket` hashes `ticket.locator` again and requires the same hex as the stored `targetDigest`. A mismatch marks the ticket invalidated. `executeTicket` hashes the consumed locator again when the stored `targetDigest` is non-empty.

The path field beside `windowId` is described in [docs/element-path.md](element-path.md).
