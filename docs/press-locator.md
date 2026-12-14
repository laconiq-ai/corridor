# Press locator

People read **LaconIQ Corridor**.

A press approval ticket carries one `ElementLocator` on its `locator` key. `DesktopService.press` builds that value after the combo parses, the destructive-shortcut check passes, `app` is a non-empty string, typing is enabled, and the application resolves. The terminal command and the MCP server set `requireApprovalForMutations` to true. That branch stores the locator. `ApprovalStore.createTicket` writes the ticket and keeps every locator field except `expiresAt`, which becomes the later of the locator expiry and the ticket expiry.

A blocked shortcut, a missing app, typing that is off, an unresolved app, or a window id that belongs to no window of that app throws before this locator exists.

## Ticket file

The file is `ticket-<ticketId>.json` under `$TMPDIR/laconiq-corridor-<uid>/approvals/`. `<uid>` is the numeric user id of the process. When `TMPDIR` is unset, the directory starts at `/tmp`. `createTicket` encodes the ticket with `outputFormatting` set to `[.sortedKeys]`. The file is compact JSON. The writer is described in [Encoding](encoding.md).

The ticket's own `refId` is the stored locator's `refId`.

`createApprovalTicket` then calls `referenceStore.extendLocatorLifetime` with that ref and the active session. `corridor press` and `desktop_press` call `press` with a nil session, so the active session is `default`. `extendLocatorLifetime` updates a locator that is already in the session file under the same ref. A press ref has no session entry. A missing session file throws `sessionNotFound`. A file that loads without that ref throws `locatorNotFound`. An expired session throws `sessionExpired`. The call is `try?`, so the session file is unchanged. The press locator stays the object inside the ticket.

`approveTicket` and `rejectTicket` write that same `locator` back. Approval and rejection change status and metadata. The locator fields stay as `createTicket` stored them.

## Fields

`ElementLocator` declares these stored properties, in this order: `refId`, `targetPid`, `bundleId`, `processStartTime`, `windowId`, `rootKind`, `pathIndices`, `role`, `subrole`, `identifier`, `titleHash`, `isSecure`, `createdAt`, `expiresAt`. Encoding is synthesized, so a nil optional leaves its key out. An empty string and an empty array are written.

With a bundle id and a window id present, the sorted keys inside `locator` are:

`bundleId`, `createdAt`, `expiresAt`, `identifier`, `isSecure`, `pathIndices`, `processStartTime`, `refId`, `role`, `rootKind`, `targetPid`, `titleHash`, `windowId`.

`subrole` stays nil, so that key is absent. `bundleId` is absent when the resolved app has a nil bundle id. `windowId` is absent when the caller omitted the window.

### refId

`@press:` followed by the resolved pid in decimal. The pid is `resolvedApp.pid`. A pid of `1001` is stored as `@press:1001`.

### targetPid

The same pid, written as a JSON number. A later press builds `ResolvedApp.pid` from this field.

### bundleId

`resolvedApp.bundleId`. On macOS, `AppResolver.resolveApplication` copies `NSRunningApplication.bundleIdentifier`. A nil bundle id leaves the key out, and the bundle-id field of the target digest is empty. A later press copies this value onto `ResolvedApp.bundleId`.

### processStartTime

`resolvedApp.processStartTime`, Unix seconds, written as a JSON number. On macOS the resolver uses `getProcessStartTime` when that result is greater than 0. The helper returns `pbi_start_tvsec` plus `pbi_start_tvusec / 1_000_000` when `proc_pidinfo` reports the process. Otherwise the resolver uses the application's launch date. Otherwise the stored number is `0.0`. A later press copies this value onto `ResolvedApp.processStartTime`.

### windowId

The initializer receives `targetWin?.id ?? windowId`.

- A missing window argument stores nil. The key is absent, and `rootKind` is `application`.
- An empty string skips the window lookup. The stored value is `""`, the key is written, and `rootKind` is `window` because the string is present.
- A non-empty id has to match a window whose id equals that string and whose pid equals the resolved app. The stored value is that window's `id`. On macOS, `AppResolver.listWindows` builds the id as `w-` plus the Core Graphics window number. `rootKind` is `window`.

A later press treats any stored string, including `""`, as a window id. It lists windows and takes the first window whose id equals that string.

### rootKind

`application` or `window`, the raw values of `ElementRootKind`. Press leaves `rootKind` unset on the call. The initializer selects `window` when `windowId` is non-nil and `application` when `windowId` is nil. The three window cases above are the whole choice.

### pathIndices

`[]`. The key is written as an empty JSON array. The path string inside the target digest is empty. How that string is built is in [Element path](element-path.md).

### role

The literal `AXApplication`.

### subrole

The default nil. The key is absent. The subrole field of the target digest is empty.

### identifier

`keyCombo.rawString`. `KeyCombo.parse` sets `rawString` to the combo with leading and trailing whitespace and newlines removed. Characters inside that trimmed string stay as the caller wrote them. `CMD+C` is stored as `CMD+C`, and `CMD + C` is stored as `CMD + C`. A combo whose key is plus, such as `cmd++`, keeps that trimmed string too. `KeyCombo.key` holds the lowercased key on the combo value. The locator field is `rawString`. The split is in [Press combo split](combo.md).

The ticket metadata key `combo` keeps the original argument, before that trim. A later press parses metadata `combo`, and the locator `identifier` stays the trimmed string.

### titleHash

`DigestEngine.sha256(resolvedApp.name)`. The result is 64 lowercase hex characters. On macOS the name is the application's `localizedName`, or `Unknown` when that name is missing. A later press builds `ResolvedApp` with `name` set to `""`.

### isSecure

The default `false`. The key is written as `false`.

### createdAt

Unix seconds from `Date()` inside the `ElementLocator` initializer. `createTicket` keeps this number. The ticket's own `createdAt` is a later `Date()` taken inside `createTicket`.

### expiresAt

The initializer sets `Date()` plus `CorridorIdentity.expiryWindow`, which is 900 seconds. `createTicket` then stores:

```swift
locator.withExpiresAt(max(locator.expiresAt, now + defaultTTL))
```

`now` is `Date()` inside `createTicket`. `DesktopService` builds `ApprovalStore()` with `defaultTTL` of the same 900 seconds. The ticket clock is taken after the locator clock, so the max is the ticket expiry. The stored locator `expiresAt` matches the ticket's `expiresAt`. `withExpiresAt` copies every other field.

## Target digest

`createTicket` hashes the locator before that expiry rewrite. `canonicalTargetString` joins seven fields with `|`:

```text
bundleId|windowId|path|role|subrole|identifier|titleHash
```

On this locator the path and the subrole are empty. A nil bundle id or a nil window id is an empty field. The six separators stay. `ApprovalTicket.computeTargetDigest` passes that string to `DigestEngine.sha256` and stores the hex on the ticket as `targetDigest`. `refId`, `targetPid`, `processStartTime`, `rootKind`, `isSecure`, `createdAt`, and `expiresAt` stay outside that string. The digest fields are in [Digests](digests.md).

`Fixtures/mock/approvals/ticket-mock-press-return-pending.json` is one stored press locator. Its `identifier` is `Return`, its `windowId` is `win_1`, its `pathIndices` is `[]`, and its canonical string is:

```text
com.laconiq.mock.editor|win_1||AXApplication||Return|2b6654193ff53c149ea5f43cadadf692ed03e9d0f115c1840d85738c4882bf78
```

The times in that fixture are the numbers in the file. A live ticket takes `createdAt` and `expiresAt` from the clocks above.

See [Key press](press.md), [Press combo split](combo.md), [Approval](approval.md), and [Ticket](ticket.md).
