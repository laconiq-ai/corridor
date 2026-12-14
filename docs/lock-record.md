# Session lock record

LaconIQ Corridor stores a session lock as a `SessionLockRecord`.

## Fields

`SessionLockRecord` has these fields. The first name is the property in code. The name in parentheses is the JSON key from `CodingKeys`.

- `sessionId` (`session_id`): `String`
- `controlState` (`control_state`): `SessionControlState`
- `lockedBy` (`locked_by`): `String?`
- `lockedAt` (`locked_at`): `Double?`, Unix time in seconds
- `expiresAt` (`expires_at`): `Double?`, Unix time in seconds
- `takeoverReason` (`takeover_reason`): `String?`
- `takeoverAt` (`takeover_at`): `Double?`, Unix time in seconds
- `lastVerifiedCheckpoint` (`last_verified_checkpoint`): `String?`

A record created with only `sessionId` sets `controlState` to `available`. The other fields start unset.

## Control states

`SessionControlState` has four cases. The code name is the case. The string after it is the raw value stored in `control_state`.

- `available` — `available`
- `agentLocked` — `agent_locked`
- `humanTakeover` — `human_takeover`
- `suspended` — `suspended`
