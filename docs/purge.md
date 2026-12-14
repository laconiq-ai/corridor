# purgeExpiredTickets

People read **LaconIQ Corridor**.

`purgeExpiredTickets` lives on the approval store. Nothing in this repository calls it.

## Where the method is defined

`ApprovalStoreProtocol` in [`Sources/LaconiqCore/Persistence/ApprovalStore.swift`](../Sources/LaconiqCore/Persistence/ApprovalStore.swift) requires:

```swift
func purgeExpiredTickets() throws -> Int
```

`ApprovalStore` implements the protocol:

```swift
public final class ApprovalStore: ApprovalStoreProtocol, @unchecked Sendable {
```

`ApprovalStore.purgeExpiredTickets` is that implementation. `ApprovalStore.init` secures `baseDirectory` and returns. The initializer leaves `purgeExpiredTickets` uncalled.

## Who calls it

In the Swift sources, the name appears as the protocol requirement and as the `ApprovalStore` method. [`docs/store.md`](store.md) and [`docs/ticket-clock.md`](ticket-clock.md) describe the method. A call expression does not appear anywhere in the tree.

`DesktopService` keeps `approvalStore` as an `ApprovalStoreProtocol`. The store methods it calls are:

- `createApprovalTicket` calls `createTicket`.
- `approveTicket` calls `approveTicket`.
- `rejectTicket` calls `rejectTicket`.
- `getTicket` calls `getTicket`.
- `listTickets` calls `listTickets`.
- `executeTicket` calls `consumeTicket`. When the consumed ticket fails a digest check or the live-target check, `executeTicket` calls `invalidateTicket`.

`CLIRunner` calls `approvalStore.createTicket` when a `type` command still needs approval.

That is the full set of `approvalStore` calls in those files.

## When

No startup path, timer, or command in this repository calls `purgeExpiredTickets`. The body runs when a caller invokes the method.

On that call the method reads the clock once, before it walks `baseDirectory`:

```swift
let now = Date().timeIntervalSince1970
```

`now` is the current Unix time in seconds. The walk selects files whose names start with `ticket-` and whose extension is `json`. For each file that decodes as an `ApprovalTicket`, the method removes the file when `ticket.expiresAt` is below `now`:

```swift
if ticket.expiresAt < now {
    try? FileManager.default.removeItem(at: file)
    purged += 1
}
```

A ticket with `expiresAt` equal to `now` stays in the directory. A file that fails to decode stays in the directory. Each decoded ticket below `now` adds 1 to the returned count. The method returns that count.
