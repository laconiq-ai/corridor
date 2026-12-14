# Element path

LaconIQ Corridor records an element's place in the accessibility tree as integers on the locator. Those integers become one string, and that string is the `path` field inside `target_digest`.

## The locator

`ElementLocator` stores the path as `pathIndices`, an array of integers. An approval ticket writes that array under `locator.pathIndices`. The session file `session-<sessionId>.json` stores the same `ElementLocator`, so the same array is on the locator there. A missing `pathIndices` key decodes as `[]`.

Each integer is a child index, starting at 0. The first integer is the first step away from the walk root. Each later integer is the child index one level deeper. `[0, 2]` is child 0, then child 2 of that child.

## The string inside target_digest

`ElementLocator.canonicalTargetString` builds the path string with:

```swift
let pathStr = pathIndices.map(String.init).joined(separator: "/")
```

`String.init` writes each integer in decimal, with no spaces and no leading zeros. The pieces are joined with `/`. A single integer has no slash. An empty array becomes an empty string.

| `pathIndices` | Path string |
| --- | --- |
| `[0, 2]` | `0/2` |
| `[0, 0]` | `0/0` |
| `[10]` | `10` |
| `[]` | empty |

That string is the third field of the canonical target string. The seven fields are joined with `|`:

```text
bundleId|windowId|path|role|subrole|identifier|titleHash
```

A nil bundle id, window id, subrole, identifier, or title hash is an empty field. The six `|` separators stay. `ApprovalTicket.computeTargetDigest` passes the whole string to `DigestEngine.sha256`. The result is 64 lowercase hex characters. The ticket file stores that hex as `targetDigest`. An approval result also writes it as `target_digest`.

The hashed string includes the path and leaves these locator fields out: `rootKind`, `refId`, `targetPid`, `processStartTime`, `isSecure`, `createdAt`, and `expiresAt`. The element value, description, and bounds are outside it as well. The other digest fields are in [docs/digests.md](digests.md). The ticket file is in [docs/store.md](store.md).

### A stored click

`Fixtures/mock/approvals/ticket-mock-click-save-pending.json` stores `pathIndices` as `[0, 0]`. The path string is `0/0`. The canonical string is:

```text
com.laconiq.mock.editor|win_1|0/0|AXButton||btn_save|000000017c8c3f34
```

The empty field between `AXButton` and `btn_save` is the missing subrole. `targetDigest` in that file is `bb41438f2ab8eb461d20fc4314077a3391481c691570be53cf340c9fa5412489`, SHA-256 of the string above.

### A press with an empty path

A press ticket uses a synthetic locator. `DesktopService` sets `pathIndices` to `[]`, `role` to `AXApplication`, and `identifier` to the combo's `rawString`. The path field is empty.

`Fixtures/mock/approvals/ticket-mock-press-return-pending.json` stores that empty array. The canonical string is:

```text
com.laconiq.mock.editor|win_1||AXApplication||Return|2b6654193ff53c149ea5f43cadadf692ed03e9d0f115c1840d85738c4882bf78
```

The empty path sits between `win_1` and `AXApplication`. `targetDigest` is `f00416d99ccf504f962511e19395e16432be68bfbdca23a4053c173e4c0c53a1`.

## How the integers are chosen

On macOS, `AXElementReader.walkElement` starts at the application, or at the requested window, with path `[]`. A child's index is its position in `kAXChildrenAttribute`. The child's path is the parent path with that index appended.

When the current element is `AXWindow` and this call is not already inside a window (`currentWindowId` is nil), each child's path is `[idx]` on its own. The window element keeps the path it already has. The comment in the reader says the child's path is relative to the window. A window reached while already inside a window keeps appending indexes, and its children do too.

`rootKind` is `window` when `windowId` is set and either the role is not `AXWindow` or the walk was already inside a window. Every other element uses `application`. An `AXWindow` found with `currentWindowId` nil stays `application` after this call fills in `windowId`. Its descendants are reached with that window id already set, so their `rootKind` is `window`.

`MacOSAccessibilityDriver.verifyElement` walks the stored integers from the application element when `rootKind` is `application`, and from the window element when `rootKind` is `window`. That walk steps through `pathIndices`. An index that is missing or out of range stops it. `consumeTicket` hashes `canonicalTargetString` again, path string included, and compares that hex with the stored `targetDigest`.

The mock driver starts at the window root with path `[]` and appends each child index. The locator's `windowId` is set, so `rootKind` is `window`. `findNode` walks `pathIndices` from that window root.

## Snapshot diff

`DesktopService.diffSnapshots` builds another index string while it matches nodes that have no identifier. The root prefix is `0`. Child `i` extends the parent prefix with `/i`, so the root's first child is `0/0`. That string is part of the match key `role:prefix:refTail`. `pathIndices` and the `path` field inside `target_digest` stay the locator path above. The match is described in [docs/diff.md](diff.md).
