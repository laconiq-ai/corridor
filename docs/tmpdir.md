# Temporary directory

LaconIQ Corridor stores local files under the process temp directory.

The temp directory is the `TMPDIR` environment variable. When `TMPDIR` is unset, the temp directory is `/tmp`.

The storage root is that directory plus one segment, `laconiq-corridor-<uid>`. `<uid>` is the numeric user id from `getuid()`.

```
$TMPDIR/laconiq-corridor-<uid>/
  approvals/
    ticket-<ticketId>.json
  session-<sessionId>.json
  session-lock-<sessionId>.json
  audit.jsonl
```

`approvals/` holds approval tickets. Each ticket file is `ticket-<ticketId>.json`.

Element locators for a session are `session-<sessionId>.json` in the storage root.

A session lock is `session-lock-<sessionId>.json` in the storage root.

The audit log is `audit.jsonl` in the storage root.
