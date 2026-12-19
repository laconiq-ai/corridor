# Glossary

LaconIQ Corridor uses these five names as the code defines them.

## Ticket

A ticket is an `ApprovalTicket` for one mutating action. It is created `pending`, with a UUID `ticketId`, the action name, the ref, a copy of the locator, a SHA-256 `targetDigest` of the locator’s canonical target string, and a SHA-256 `argumentsDigest` of the sorted arguments. It lasts 15 minutes: `expiresAt` is `createdAt` plus 900 seconds. Status then becomes `approved`, `consumed`, `rejected`, `expired`, or `invalidated`. The store writes `ticket-<ticketId>.json` under the approvals directory.

## Locator

A locator is an `ElementLocator`: the stored structure of one accessibility element, separate from the live element. It records the ref, target process id, bundle id, process start time, window id, root kind (`application` or `window`), child `pathIndices`, role, subrole, identifier, title hash, and whether the field is secure. `ReferenceStore` saves locators in the session file, keyed by ref, for the same 15-minute window. The canonical target string joins bundle id, window id, path, role, subrole, identifier, and title hash with `|`.

## Ref

A ref is the string that names one element from a snapshot. The snapshot assigns `@<snapshotId>:e<n>`. On macOS the snapshot id is `s` plus eight lowercase hex characters; the tool schema example is `@s1:e2`. Callers pass it as `ref` or `refId`. `ReferenceStore` looks up the locator by that string. In the current process, `RefRegistry` maps the same string to the live accessibility element, and it expands a bare id such as `e4` with the active snapshot id.

## Approval

Approval sets a pending ticket to `approved`. A person runs `corridor approve <ticketId>`. The command records `approvedBy`, and the default name is `cli_operator`. The action runs on a later retry that passes `approval_ticket` and consumes the ticket. MCP tools cannot approve tickets. Approval is accepted only from `pending`, and only before `expiresAt`.

## Handshake

The handshake is the package id, a space, and the version. The current string is `laconiq-corridor 1.3.2`. `corridor --version` prints it in the version envelope. Help text starts with it, and the MCP launch log prints it. The MCP `initialize` instructions begin with `Handshake:` and that string. `serverInfo.version` is the version alone; the handshake is the package id and the version together.
