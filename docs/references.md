# Element references

LaconIQ Corridor names each element in a snapshot with an `@ref` id. Pass that id back as `ref` to click, type, set a value, focus, or verify. The stored locator and the approval ticket for that element share one clock: 15 minutes, which is `900` seconds.

## The id

A snapshot walks the accessibility tree from the root, depth first. The first element is `e1`, the next is `e2`, and so on. The id is `@`, then the snapshot id, then `:e` and that number.

`desktop_snapshot` and `corridor snapshot` use the macOS driver. Its snapshot id is `s`, the process id, `_`, the low 16 bits of the current unix time, `_`, and a counter that starts at `1`. The first element of the first snapshot in that process has this shape:

`@s4321_999_1:e1`

Here `4321` stands in for the process id, and `999` for those 16 bits. Each later snapshot in the same process uses the next counter.

With `--mock`, snapshot ids are `s1`, `s2`, and so on. The published schema example `@s1:e2` is that shape: snapshot `s1`, element `e2`.

In the snapshot JSON the field is `ref_id`. Copy the whole value, including `@`.

```json
{"ref_id": "@s1:e2", "role": "AXButton"}
```

The process that just captured the snapshot can also resolve a bare `e4` against the snapshot it currently holds. The file on disk is keyed by the full `@<snapshotId>:eN` string, so a later process needs the full id.

The walk stops at the depth cap and the element cap. Depth defaults to 12 and stops at 50. The element count defaults to 1000, and the schema maximum is 1000. An element past either cap has no id.

With `skeleton` set, an empty `AXGroup` or `AXGenericElement` can be left out of the returned tree after its locator is already recorded. Copy an id from a node that is present in `tree`.

## What a snapshot stores

The snapshot response includes the tree. The session file stores one structural locator per id: process id, bundle id, process start time, window id, whether the root is the application or a window, the child-index path, role, subrole, identifier, a hash of the title, whether the field is secure, `createdAt`, and `expiresAt`. A secure field is marked on the locator. In the tree its value is `[PROTECTED_SECURE_FIELD]`.

The default session id is `default`. A session id is 1 to 64 characters and may contain letters, digits, `-`, and `_`. Pass another id as `session_id` on a tool, or as `--session` / `-s` on the command.

The file is:

`$TMPDIR/laconiq-corridor-<uid>/session-<sessionId>.json`

`<uid>` is the numeric user id of the process. When `TMPDIR` is unset, the directory is under `/tmp`. The directory is mode `0700`. The file is mode `0600`. Ticket files live beside it, under `approvals/`. See [Approval](approval.md).

A session holds at most 500 locators. A save past that drops the oldest by `createdAt`. A save also drops locators whose own `expiresAt` has passed. When the session file itself has expired, the save starts a new record.

## How a later call finds the id

`desktop_click`, `desktop_type`, `desktop_set_value`, `desktop_focus`, and `desktop_verify_state` take `ref`. The server also accepts `refId`. The commands `corridor click`, `corridor type`, `corridor set-value`, `corridor focus`, and `corridor verify` take the id as the positional argument or as `--ref` / `-r`. See [MCP tools](tools.md).

```json
{"ref": "@s1:e2", "session_id": "default"}
```

When you pass `session_id`, lookup reads only that session. A missing id is not found. An id that is present and past `expiresAt` fails as expired. Loading an expired session deletes its file.

When you omit `session_id`, lookup tries three places, in order:

1. If the id contains `:`, the text between `@` and `:` is tried as a session id when that text is a legal session id. On a Mac snapshot that text is the snapshot id. This step opens a session only when a session file already uses that snapshot id as its name.
2. The session named `default`.
3. Every other session file that has not expired.

Pass `session_id` when the snapshot used a session other than `default`. An explicit session stays on that session.

The process that captured the snapshot keeps the live accessibility elements for that snapshot. The next snapshot in the same process replaces that live map. The session file still has the earlier locators until they expire or the 500 cap drops them. A click uses the stored locator and the live element in the process that performs the click.

## The shared 15 minutes

The shared expiry constant `expiryWindow` is `900` seconds. That one window is the lifetime of an element locator and of an approval ticket. `corridor --help` states the same rule: tickets and element locators stay valid for 15 minutes.

A new locator sets `expiresAt` to 15 minutes after it is built. A snapshot save sets the session file's `expiresAt` to 15 minutes after that save. A later snapshot leaves the `expiresAt` of earlier locators where it was. A ticket sets `expiresAt` to `createdAt + 900`. A record is expired when the current time is greater than `expiresAt`. The instant at `expiresAt` is still valid.

Creating a ticket holds the matching stored locator at least until the ticket's `expiresAt`. The locator copied onto the ticket uses the later of the locator's expiry and the ticket's expiry. When the ticket ends after the session file, the session file's `expiresAt` moves out to the same instant. That hold is what makes `corridor approve`, and a retry of the same ref, possible inside the window. The ticket steps are in [Approval](approval.md).

An expired locator fails with: `Locators last 15 minutes, the same window as approval tickets. Capture a fresh snapshot, then retry.`

An expired session fails with: `Sessions last 15 minutes. Capture a fresh snapshot, then retry.`

Agent locks default to the same 900 seconds. A human takeover stays until a person releases it, and that lock has no `expiresAt`.

A press targets the application. Its ticket id is `@press:` plus the application pid. The session file keeps snapshot locators, and that press id stays out of the file.
