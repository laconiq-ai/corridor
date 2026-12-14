# Store clocks

People read **LaconIQ Corridor**.

LaconIQ Corridor sets the expiry default on `ApprovalStore`, `ReferenceStore`, and `SessionLockManager` from `CorridorIdentity.expiryWindow`. That constant is in `Sources/LaconiqCore/CorridorIdentity.swift`. It is a `TimeInterval` of `900`. The comment on it says one lifetime for approval tickets and element locators: 15 minutes.

## ApprovalStore

`ApprovalStore` is in `Sources/LaconiqCore/Persistence/ApprovalStore.swift`. `init` takes `defaultTTL` with a default of `CorridorIdentity.expiryWindow` and stores `max(0.0, defaultTTL)` on `defaultTTL`.

`createTicket` applies that stored value. It reads `now` from `Date().timeIntervalSince1970`, sets `ticketExpiresAt` to `now + defaultTTL`, and writes the ticket with `expiresAt` set to `ticketExpiresAt`.

## ReferenceStore

`ReferenceStore` is in `Sources/LaconiqCore/Persistence/ReferenceStore.swift`. `init` stores `ReferenceStoreConfiguration.default` when the caller passes no configuration. `ReferenceStoreConfiguration.default` sets `defaultTTL` to `CorridorIdentity.expiryWindow`. The configuration `init` takes the same default and stores `max(0.0, defaultTTL)` on `defaultTTL`.

`save` applies that value. It reads `now` from `Date().timeIntervalSince1970` and writes the session record with `expiresAt` set to `now + configuration.defaultTTL`.

`sweepExpiredSessions` reads the same `configuration.defaultTTL` when `readSessionRecord` fails for a session file. It deletes that file when `now - modDate.timeIntervalSince1970` is greater than `configuration.defaultTTL`. `now` is `Date().timeIntervalSince1970`, and `modDate` is the file modification date.

## SessionLockManager

`SessionLockManager` is in `Sources/LaconiqCore/Governance/SessionLockManager.swift`. `init` takes `defaultTTL` with a default of `CorridorIdentity.expiryWindow` and stores that argument on `defaultTTL`.

`acquireLock` applies it. `effectiveTTL` is the `ttl` argument when the caller passes one, and `defaultTTL` when `ttl` is nil. It reads `now` from `Date().timeIntervalSince1970` and writes the lock record with `expiresAt` set to `now + effectiveTTL`.

The deadlines those writes store are described in [Expiry](expiry.md).
