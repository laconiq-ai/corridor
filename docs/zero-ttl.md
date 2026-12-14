# Zero TTL

People read **LaconIQ Corridor**.

`ApprovalStore` stores a TTL of `0` as `0.0`. `createTicket` then writes the ticket's `expiresAt` as the same Unix time it writes in `createdAt`.

## The TTL the store keeps

`ApprovalStore` is in [`Sources/LaconiqCore/Persistence/ApprovalStore.swift`](../Sources/LaconiqCore/Persistence/ApprovalStore.swift). `init` takes `defaultTTL` and stores `max(0.0, defaultTTL)` on the `defaultTTL` property.

```swift
public init(baseDirectory: URL? = nil, defaultTTL: TimeInterval = CorridorIdentity.expiryWindow) throws {
    self.defaultTTL = max(0.0, defaultTTL)
```

A `defaultTTL` argument of `0` makes `max(0.0, defaultTTL)` return `0.0`. That store's `defaultTTL` is `0.0`.

The parameter default is `CorridorIdentity.expiryWindow` in [`Sources/LaconiqCore/CorridorIdentity.swift`](../Sources/LaconiqCore/CorridorIdentity.swift). That constant is `900`. The comment on it says one lifetime for approval tickets and element locators: 15 minutes.

`DesktopService` in [`Sources/LaconiqCore/Service/DesktopService.swift`](../Sources/LaconiqCore/Service/DesktopService.swift) calls `ApprovalStore()` when the caller omits `approvalStore`. That call uses the parameter default, so the service store keeps `900`. A store whose TTL is `0` is constructed with `defaultTTL: 0`.

## The expiresAt createTicket stores

`createTicket` reads one `now` from `Date().timeIntervalSince1970`. It sets `ticketExpiresAt` to `now + defaultTTL` and passes that number as the ticket's `expiresAt`.

```swift
let now = Date().timeIntervalSince1970
let ticketExpiresAt = now + defaultTTL
let storedLocator = locator.withExpiresAt(max(locator.expiresAt, ticketExpiresAt))
```

With `defaultTTL` of `0`, `now + defaultTTL` is `now`. The ticket is built with `createdAt: now` and `expiresAt: ticketExpiresAt`, so both fields hold that same `now`. `now` is Unix time in seconds. The encoded ticket uses the JSON key `expiresAt`.

`ApprovalTicket.init` fills a nil `expiresAt` with `createdAt + CorridorIdentity.expiryWindow`. `createTicket` passes `expiresAt: ticketExpiresAt`, and that value is `now`, so the stored deadline is `now`.

The locator saved on the ticket is that `storedLocator`. `withExpiresAt` in [`Sources/LaconiqCore/Driver/DriverTypes.swift`](../Sources/LaconiqCore/Driver/DriverTypes.swift) returns a copy whose `expiresAt` is the argument. The other locator fields stay as they were. The comment on `withExpiresAt` says the target digest ignores this field.

`max(locator.expiresAt, ticketExpiresAt)` picks the later number. With a zero TTL, `ticketExpiresAt` is `now`, so the copy's `expiresAt` is the incoming locator's `expiresAt` when that value is later than `now`, and `now` when the incoming `expiresAt` is earlier or equal.

`createTicket` writes the ticket with status `pending` and returns that ticket. The write uses `JSONEncoder` with `sortedKeys`.

## What later calls do with that expiresAt

`ApprovalTicket.isExpired` reads the clock when the property is evaluated:

```swift
public var isExpired: Bool {
    Date().timeIntervalSince1970 > expiresAt
}
```

The comparison is `>`. A clock reading equal to the stored `expiresAt` makes `isExpired` false. A clock reading greater than that stored `now` makes `isExpired` true.

`getTicket` decodes the file, then sets the returned status to `expired` when the stored status is `pending` and `isExpired` is true. The file keeps status `pending` and keeps the stored `expiresAt`.

`approveTicket` requires stored status `pending`. When `isExpired` is true it sets status to `expired`, writes that ticket, and throws `ApprovalError.ticketExpired` with the stored `expiresAt`. When `isExpired` is false it writes status `approved` and keeps `expiresAt` as the stored value.

`consumeTicket` allows the clock check only after the stored status is `approved`. When `isExpired` is true it writes status `expired` and throws `ApprovalError.ticketExpired` with the stored `expiresAt`.

`purgeExpiredTickets` takes one `now` from `Date().timeIntervalSince1970` before the loop. It deletes a ticket file when `ticket.expiresAt < now`. An `expiresAt` equal to that `now` leaves the file in place.

`rejectTicket` writes status `rejected` for a pending ticket and keeps the stored `expiresAt`. The method leaves `isExpired` unread.

`invalidateTicket` writes status `invalidated` and keeps the stored `expiresAt`. The method leaves `isExpired` unread.

`listTickets` returns the status stored in each file and leaves `isExpired` unread.

A time equal to `expiresAt` for any TTL is described in [Ticket clock](ticket-clock.md). The `900` default is described in [Store clocks](store-clocks.md).
