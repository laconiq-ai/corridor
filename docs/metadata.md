# Ticket metadata

LaconIQ Corridor writes a `metadata` map when it creates an approval ticket. Every value in the map is a string. The ticket file stores the map under `metadata`.

## Written on every create

Create sets these keys on every new ticket:

- `createdAtIso` is the create time as an ISO-8601 string. It is the same instant as the ticket's `createdAt` field, which is Unix seconds.
- `createdPid` is the process id of the process that created the ticket, written as a decimal string.
- `sessionId` is the session the ticket is bound to. The usual value is `default`.

Create writes `callerId` when the call includes a caller id, and `spaceId` when the call includes a space id. Click, type, set-value, focus, and press include neither, so their tickets carry the three keys above plus the action keys in the next section.

## Written for the action

The action copies its argument pairs into `metadata`. Create then sets `createdAtIso`, `createdPid`, and `sessionId`.

Click (`click`):

- `refId` is the element ref.
- `headed` is `true` or `false`.

Type (`type`):

- `refId` is the element ref.
- `text` is the characters to type.
- `clearExisting` is `true` or `false`.

Set value (`set-value`):

- `refId` is the element ref.
- `value` is the string written into the field.

Focus (`focus`):

- `refId` is the element ref.

Press (`press`):

- `combo` is the key combination.
- `app` is the target application.
- `windowId` is the target window id. With no window, the value is an empty string.

The terminal `type` command writes `refId`, `text`, and `clearExisting`, then create adds `createdAtIso`, `createdPid`, and `sessionId`. `desktop_type` stores the same keys.

## Typed text

`text` is the metadata field that holds typed text. It is the character string the type action sends to the element.

`value` holds the field string for set-value. `combo` holds the key combination. The remaining create fields hold a ref, a flag, an application name, a window id, a timestamp, a process id, or a session id.

The ticket file keeps that typed text in `metadata`. `corridor ticket` and `desktop_get_ticket` return `arguments_digest` for the argument map. The characters stay in the file.

## After the ticket exists

Later steps add keys to the same map:

- Approve adds `approvedAt`, and `approvedBy` when a name is given.
- Reject adds `rejectedAt`, `rejectedBy` when a name is given, and `rejectionReason` when a reason is given.
- Consume adds `consumedAt` and `consumedByPid`.
- A target-digest mismatch adds `invalidationReason` with the value `Tampered target digest`.
- Invalidate adds `invalidatedAt` and `invalidationReason`.
