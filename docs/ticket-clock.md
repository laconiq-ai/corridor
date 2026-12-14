# Ticket clock

People read **LaconIQ Corridor**.

A time equal to `expiresAt` is still valid. `ApprovalTicket.isExpired` is false at that instant, because the check is the current Unix time greater than `expiresAt`.

## Comparison

`ApprovalTicket.isExpired` in [`Sources/LaconiqCore/Persistence/ApprovalStore.swift`](../Sources/LaconiqCore/Persistence/ApprovalStore.swift) reads the clock when the property is evaluated:

```swift
public var isExpired: Bool {
    Date().timeIntervalSince1970 > expiresAt
}
```

`Date().timeIntervalSince1970` is the current Unix time in seconds. `expiresAt` is the ticket's stored Unix time in seconds. The operator is `>`.

Equal numbers make that comparison false, so `isExpired` is false.

`createTicket` sets `expiresAt` to `now + defaultTTL`. `now` is `Date().timeIntervalSince1970` at creation. The store keeps `defaultTTL` as `max(0.0, defaultTTL)`. The initializer default is `CorridorIdentity.expiryWindow`, which is `900`.

`DesktopService.getTicket`, `DesktopService.approveTicket`, and `DesktopService.listTickets` call the store methods of the same names. `DesktopService.executeTicket` calls `approvalStore.consumeTicket`.

## getTicket

`getTicket` decodes the file and then runs:

```swift
if ticket.status == .pending && ticket.isExpired {
    ticket.status = .expired
}
```

The returned object uses that status. The file stays as stored. A pending ticket read at a time equal to `expiresAt` has `isExpired` false, so the returned `status` stays `pending`.

## approveTicket

`approveTicket` requires stored status `pending`, then runs:

```swift
guard !ticket.isExpired else {
    ticket.status = .expired
    try writeTicket(ticket, to: fd)
    throw ApprovalError.ticketExpired(ticketId: ticketId, expiresAt: ticket.expiresAt)
}
```

A pending ticket at a time equal to `expiresAt` passes that guard. The method writes status `approved` and keeps the stored `expiresAt`.

## consumeTicket

`consumeTicket` runs the clock check after the status switch, and only an `approved` ticket reaches it:

```swift
if ticket.isExpired {
    ticket.status = .expired
    try writeTicket(ticket, to: fd)
    throw ApprovalError.ticketExpired(ticketId: ticketId, expiresAt: ticket.expiresAt)
}
```

An approved ticket at a time equal to `expiresAt` continues past that check. The method then compares `ApprovalTicket.computeTargetDigest(locator:)` with the stored `targetDigest`. Matching digests write status `consumed`.

A stored status of `expired` throws `ApprovalError.ticketExpired` from the status switch, before this clock check.

## purgeExpiredTickets

`purgeExpiredTickets` takes one `now` from `Date().timeIntervalSince1970` before the loop. It deletes a ticket file when `ticket.expiresAt < now`.

```swift
if ticket.expiresAt < now {
    try? FileManager.default.removeItem(at: file)
    purged += 1
}
```

`expiresAt` equal to `now` leaves the file in place. This method compares `expiresAt` with that `now` directly.

`ApprovalStoreProtocol` requires `purgeExpiredTickets`. The Swift sources contain that requirement and this implementation. No other Swift file calls the method.

## Calls that leave the clock unread

`rejectTicket` writes status `rejected` for a pending ticket and leaves `isExpired` unread.

`invalidateTicket` writes status `invalidated` and leaves `isExpired` unread.

`listTickets` returns the status stored in each file and leaves `isExpired` unread.
