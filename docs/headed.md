# Headed

People read **LaconIQ Corridor**.

`headed` is the boolean argument on click. The default is false. The first click stores that boolean on the approval ticket. The retry has to send the same value before the press runs.

## Default

The terminal flag is the exact argument `--headed`. It has no short form. `extractFlag` returns true when that argument is present and false when it is absent.

```sh
corridor click @s1:e2
corridor click @s1:e2 --headed
```

The first command stores `false`. The second stores `true`. Help lists this command as `click <refId> [options]`. `--headed` is one of those options.

`desktop_click` uses `(args["headed"] as? Bool) ?? false`. A missing key is false. A value that fails the boolean cast is false. JSON `true` stores `true`. JSON `false` stores `false`.

`DesktopService.click` declares `headed: Bool = false`. The helper `click(refId:)` calls it with `headed: false`.

`ActionBridge.click(refId:headed:)` also defaults to false. That function performs `AXPress`, then `AXConfirm`. The click path used by the command and the tool is `AXActionExecutor.performClick`, which takes an element and a locator.

## Where it is stored

The command and the MCP launch both set `requireApprovalForMutations` to true. The first click calls `createApprovalTicket` with `refId` and `headed`. The boolean is the string `true` or `false`.

Those arguments are copied into the ticket `metadata` map, so `headed` holds that string. `ApprovalStore.createTicket` then sets `createdAtIso`, `createdPid`, and `sessionId` on the same map. The arguments map is folded into `argumentsDigest`, the SHA-256 of the sorted pairs joined by `&`:

`headed=false&refId=<refId>`

or

`headed=true&refId=<refId>`

The file is `ticket-<ticketId>.json` under `$TMPDIR/laconiq-corridor-<uid>/approvals/`. An unset `TMPDIR` uses `/tmp`. `<uid>` is the process user id. The ticket id is a UUID. The approvals directory is mode `0700`. The ticket file is mode `0600`.

On a retry, `extractArgumentsDictionary` rebuilds `refId` from the ticket and copies `metadata["headed"]` when that key is present.

An MCP call that includes a boolean `headed` also copies it into the audit summary. `headed` is a verbatim audit key, so the summary records `true` or `false`. The retry reads the ticket file. Ticket lifetime is in [Approval](approval.md).

## What it changes in the action

The first click returns approval required and leaves the element unpressed. See [Approval](approval.md). The boolean is part of the arguments the retry repeats.

The terminal retry and the `desktop_click` retry both pass `expectedArguments` with `refId` and `headed`, and `headed` is again `true` or `false`. `executeTicket` hashes that map and compares it with the stored `argumentsDigest` before `consumeTicket`. A different boolean returns `TAMPERED_ARGUMENTS_DIGEST` and the message says the arguments digest does not match. `consumeTicket` has not run, so the ticket keeps its current status.

A matching digest consumes the ticket. The click case then calls `driver.performClick(locator:)`. The macOS driver and the mock driver both take the locator. `AXActionExecutor.performClick` performs `AXPress`. Success records `actionType` `AXPress` and the message `Clicked element '<refId>' via native AXPress action.` When `AXPress` fails, it performs `AXConfirm`. Success records `actionType` `AXConfirm` and the message `Clicked element '<refId>' via native AXConfirm action.` Both boolean values take that call. When both actions fail, the driver raises `unsupportedInputMode` and names the AX error codes.

The `desktop_click` schema properties are `ref`, `approval_ticket`, and `session_id`. The tool list is in [MCP tools](tools.md). `dispatchToolExecution` passes the call arguments through, and the click case reads `headed` from that object.

A service built with `requireApprovalForMutations` false skips the ticket. `click` then calls `driver.performClick(locator:)` with the locator. `CLIRunner` and the MCP launch in `main.swift` both set the flag to true, so those launches take the ticket path above.
