# Privacy

LaconIQ Corridor keeps its records on this machine. There is no account. There is no upload path in this tool.

The MCP launch does not sign in. `LACONIQ_MCP_BROKER_CONTEXT` is optional. When it is unset, LaconIQ Corridor starts with no broker file. When it is set, LaconIQ Corridor reads that local file. A set but invalid file stops startup. The file stays on this machine.

The sources contain no HTTP client. None of the seventeen tools sends a file, a snapshot, or a log to a server. `https://corridor.laconiq.ai` is the page name. The process does not request it. `laconiq-corridor mcp` reads newline-delimited JSON-RPC on standard input and writes replies on standard output. The program that starts the process reads those replies. Ordinary field text in a snapshot is part of that reply.

## What stays on the machine

Files are written under:

`$TMPDIR/laconiq-corridor-<uid>/`

`<uid>` is the numeric user id of the process. When `TMPDIR` is unset, the directory is under `/tmp`. The directory is created mode `0700` and owned by that user. Ticket storage and session storage set the mode back to `0700` when it differs. They stop if the path is a symbolic link, is not a directory, or is owned by another user. Files written there are mode `0600`.

- `audit.jsonl` is appended by the MCP server.
- `ticket-<ticketId>.json` is an approval ticket.
- `session-<sessionId>.json` holds element locators. The default session id is `default`.
- `session-lock-<sessionId>.json` is written when a session lock is stored.

A session file stores the session id, times, pid, bundle id, and locators. A locator stores the ref, pid, bundle id, window id, path, role, subrole, identifier, a title hash, and `isSecure`. The accessibility value is not in the locator. The title hash is 16 hexadecimal characters computed from the title bytes.

A ticket file stores an arguments digest and `metadata`. For type, that map includes the text. For set-value, that map includes the value. Those strings stay in the ticket file so a later retry can be checked against the same arguments. The approval-required reply leaves them out. It includes the ticket id, the action, the ref, the target digest, the expiry, and the instruction to run `corridor approve <ticketId>`. The terminal form of that reply also includes the arguments digest and the role. `desktop_get_ticket` returns the ticket id, action, ref, role, status, target digest, arguments digest, created time, expiry time, and that same instruction. `metadata` is not in that view.

The type result message is `Dispatched typed text to element '<ref>'`. A successful set-value message is `Successfully set value on element '<ref>'`, and its metadata is the ref and the role.

## Secure fields

On the macOS reader, a field is classified before its value is read. The value attribute is not copied when either of these is true.

- The role or the subrole is `AXSecureTextField`.
- The identifier, description, title, or role description contains one of these words: `password`, `passcode`, `secret`, `token`, `ssn`, `api_key`, `apikey`, `api-key`, `api key`, `pin`, `credential`, `social security`, `social_security`. Hyphens and underscores in those strings are treated as spaces.

The snapshot value is then `[PROTECTED_SECURE_FIELD]`, and the locator records `isSecure`. The mock driver uses the same mask.

## Audit redaction

The MCP server scrubs argument values and summary values before it appends a line to `audit.jsonl`. If the lowercased key contains any of `text`, `value`, `secret`, `token`, `password`, `passcode`, `credential`, `ssn`, `api_key`, `auth`, `private`, `title`, `desc`, `description`, `label`, `window`, `content`, `input`, `query`, `message`, `checkpoint`, or `reason`, the value is `[REDACTED]`.

Otherwise a boolean is recorded as `true` or `false`. A number is kept only for a structural name. A string is kept only when the key is a structural name, the string is at most 256 characters, and the string does not contain `UIElementNode` or `"children":`. Every other value is `[REDACTED]`.

Structural names, compared in lowercase, are `ref`, `refid`, `session`, `session_id`, `sessionid`, `app`, `action`, `role`, `skeleton`, `headed`, `max_depth`, `maxdepth`, `max_elements`, `maxelements`, `limit`, `ticket_id`, `ticketid`, `approval_ticket`, `approvalticket`, `promptifneeded`, `clear`, `clearfirst`, `clearexisting`, `expected_role`, `expectedrole`, `operator_id`, `operatorid`, `combo`, `identifier`, `element_count`, `elementcount`, `status`, `outcome`, `error_code`, `errorcode`, and `pid`.

The arguments digest on the audit event is the digest of the scrubbed strings. The audit file is mode `0600`, owned by the current user, and must be a regular file. The MCP server exits at startup if the audit directory cannot be created, is a symbolic link, or is owned by another user.
