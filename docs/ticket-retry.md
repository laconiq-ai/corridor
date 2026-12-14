# executeTicket

People read LaconIQ Corridor.

`DesktopService.executeTicket` runs the action stored on an approval ticket. The terminal runner and the MCP server call it when the caller supplies a ticket id. When that id is absent, those callers call `click`, `type`, `setValue`, `press`, or `focus`. With approval required, that call stores a new ticket at status `pending` and returns `approval_required`.

The method is `executeTicket` in `Sources/LaconiqCore/Service/DesktopService.swift`. `DesktopServiceProtocol` declares the same method in `Sources/LaconiqCore/Service/ServiceTypes.swift`. A one-argument wrapper on that protocol calls it with every expected field `nil`. The runner and the MCP server use the full method.

## A supplied ticket id

A ticket id is supplied when the value is a string. An empty string is still supplied.

On the terminal, `parseCommand` in `Sources/LaconiqCore/CLI/CLIRunner.swift` reads `--approval-ticket`, `-t`, `--approval-ticket=<id>`, and `-t=<id>` for `click`, `type`, `set-value`, and `press`. `extractOption` returns that string. A flag with no following argument leaves the id unset. `focus` has no ticket field.

On the MCP server, `MCPServerEngine` reads `approval_ticket`, then `approvalTicket`, for `desktop_click`, `desktop_type`, `desktop_set_value`, `desktop_press`, and `desktop_focus`. A string value, including `""`, is the supplied id. A missing key, JSON `null`, or a non-string value leaves the id unset.

When the id is set, dispatch calls `executeTicket`.

| Caller | Expected action | Expected ref | Expected arguments | Session |
| --- | --- | --- | --- | --- |
| `corridor click` | `click` | the ref | `refId`, `headed` | the command session |
| `corridor type` | `type` | the ref | `refId`, `text`, `clearExisting` | the command session |
| `corridor set-value` | `set-value` | the ref | `refId`, `value` | the command session |
| `corridor press` | `press` | `nil` | `combo`, `app`, `windowId` | `nil` |
| `desktop_click` | `click` | the ref | `refId`, `headed` | `session_id` or `sessionId` |
| `desktop_type` | `type` | the ref | `refId`, `text`, `clearExisting` | `session_id` or `sessionId` |
| `desktop_set_value` | `set-value` | the ref | `refId`, `value` | `session_id` or `sessionId` |
| `desktop_press` | `press` | `nil` | `combo`, `app`, `windowId` | `nil` |
| `desktop_focus` | `focus` | the ref | `refId` | `session_id` or `sessionId` |

`headed` and `clearExisting` are the strings `true` or `false`. An omitted window is sent as `windowId` `""`. The terminal passes `callerId` and `spaceId` as `nil`. The MCP server passes `brokerContext?.conversationId` and `brokerContext?.spaceId`.

`corridor press` refuses a destructive combo in the runner before this call. The code is `DESTRUCTIVE_SHORTCUT_BLOCKED` and the exit is `1`.

### What the retry runs

Those callers always pass `expectedAction`, so `executeTicket` reads the ticket before `consumeTicket`. A missing file throws `ServiceError.ticketNotFound`. The code is `TICKET_NOT_FOUND`. That throw writes no ticket file.

The same read checks the stored ticket against the expected action, ref, session, caller, space, and arguments digest. A mismatch throws, and `consumeTicket` has not run. The session check runs when the passed session is non-nil. The caller and space checks run when both the passed value and the stored value are non-nil. The arguments-digest check runs when `expectedArguments` is non-nil and the stored `argumentsDigest` is non-empty.

`consumeTicket` then takes the file lock. Status `approved` is the status that can continue. `pending` throws `ticketNotApproved`. `consumed`, `expired`, `rejected`, and `invalidated` throw their own errors. An `approved` ticket with `isExpired` true is written as `expired` and throws `ticketExpired`. An `approved` ticket whose locator digest differs from `targetDigest` is written as `invalidated` and throws `tamperedTargetDigest`. The matching `approved` ticket is written as `consumed`. The driver uses that returned ticket. Those earlier throws leave the driver uncalled.

After consume, `executeTicket` hashes the locator and the rebuilt arguments again. A non-empty stored digest that differs invalidates the ticket and throws. For every stored action other than `press`, it calls `driver.verifyElement`. A failed or unverified check invalidates the ticket and throws.

The driver call is the retry:

| Stored `action` | Driver call |
| --- | --- |
| `click` | `performClick` |
| `set-value` | `performSetValue` with `metadata["value"]`, or `""` when that key is absent |
| `focus` | `performFocus` |
| `type` | `performType` |
| `press` | `performPress` |

`type` uses `metadata["text"]`, or `""` when that key is absent. `clearExisting` is true only when `metadata["clearExisting"]` equals `true`. `typingIntervalMs` and `pressReturnAfter` come from `TypeOptions` defaults, `15` and `false`.

`type` and `press` require `allowPhysicalKeyboard`. The operator runner and both MCP launches set that flag true. A false flag throws `pilotKeyboardDisabled` inside the `type` or `press` arm. For `type`, `verifyElement` has already run. `press` skips `verifyElement`, parses `metadata["combo"]`, and throws `destructiveShortcutBlocked` when that combo is destructive. The press target is a `ResolvedApp` built from the locator pid, bundle id, and process start time, with name `""`. A stored locator `windowId` selects a window from `listWindows`.

Any other stored action throws `unsupportedOperation`. The reason is `Action '<action>' cannot be resumed from an approval ticket.`

The one-argument wrapper skips the pre-consume read, because every expected field is `nil`. `consumeTicket` still runs. A missing file then throws `ticketNotFound` from the store. The terminal and MCP callers do not use that wrapper.

A successful `executeTicket` returns the driver `ActionExecutionResult`. The terminal prints a JSON envelope for that command and exits `0`. The MCP tool returns `ok` true, `command` `click`, `type`, `set_value`, `press`, or `focus`, and the same result in `data`.

Status writes after consume are in [Ticket status](ticket-status.md). The MCP process that stays up across approve is in [Approval retry](retry.md).

## An absent ticket id

An absent id takes the create path. Dispatch calls the matching service method.

The operator runner builds `DesktopService` with `requireApprovalForMutations` true in `CLIRunner.execute`. The MCP entry in `Sources/laconiq-corridor/main.swift` and `MCPServer` in `Sources/laconiq-corridor/MCPServer.swift` do the same. `DesktopServiceConfiguration.default` sets the flag false. With the flag false, `click`, `setValue`, `focus`, `type`, and `press` call the driver and write no ticket. The launches above set the flag true, so an absent id stores a ticket.

`createApprovalTicket` calls `ApprovalStore.createTicket`. The new status is `pending`. `expiresAt` is the create time plus the store `defaultTTL`. `DesktopService` builds that store with `ApprovalStore()`, whose TTL is `CorridorIdentity.expiryWindow` (900 seconds). The same helper then calls `extendLocatorLifetime` for the ticket ref until `expiresAt`. The press ref is `@press:<pid>`. The comment on that call records that press targets are synthetic and are not stored as element refs. The extend call is `try?`, so a missing ref still returns the new ticket.

Each service method reaches that helper after its own checks:

- `click` checks takeover and resolves the ref. Arguments are `refId` and `headed`.
- `setValue` checks takeover and resolves the ref. Arguments are `refId` and `value`. Metadata starts as `value`.
- `focus` checks takeover and resolves the ref. Arguments are `refId`.
- `type` checks takeover, resolves the ref, and requires `allowPhysicalKeyboard`. Arguments are `refId`, `text`, and `clearExisting`. Metadata starts as `text` and `clearExisting`. A false keyboard flag throws `pilotKeyboardDisabled` and writes no ticket.
- `press` checks takeover, parses the combo, rejects a destructive combo, requires `app`, requires `allowPhysicalKeyboard`, resolves the application, and resolves a non-empty window id. The locator role is `AXApplication`, the identifier is `keyCombo.rawString`, and the title hash is the SHA-256 of the application name. Arguments and metadata are `combo`, `app`, and `windowId`.

`createApprovalTicket` copies every argument into metadata before `createTicket`. `createTicket` also stores `createdAtIso`, `createdPid`, and `sessionId` on metadata.

`corridor click`, `corridor set-value`, and `corridor press` call those methods when the id is absent. `corridor focus` always calls `focus`, because that command never reads a ticket id. `corridor press` still rejects a destructive combo in the runner first, so that combo writes no ticket.

`corridor type`, when the service is a `DesktopService` and approval is required, writes the ticket in the runner and returns before `type`. It loads the locator with `referenceStore.getLocator`. A missing locator throws `elementNotFound`. The arguments and the metadata are both `refId`, `text`, and `clearExisting`. The session is the command session. It then extends the locator lifetime until `expiresAt`. This path leaves `allowPhysicalKeyboard` unread. When the service is not a `DesktopService`, or approval is off, the runner calls `type`.

The terminal prints the payload from `printApprovalRequired` and returns exit `5`. The MCP result has `ok` false and `status` `approval_required`, plus `ticketId`, `ticket_id`, `action`, `refId`, `ref_id`, `targetDigest`, `target_digest`, `expiresAt`, `expires_at`, `message`, and `instructions`. The message is `Action '<action>' requires approval before execution.` The instruction string is `A person runs 'corridor approve <ticketId>' in a terminal, then retries the same action with approval_ticket.`

The flag forms are in [Approval ticket flag](approval-flag.md).
