# Modes

People read **LaconIQ Corridor**.

Tickets, locators, locks, and the audit file use one storage root. `Sources/LaconiqCore/CorridorIdentity.swift` builds that root as `laconiq-corridor-<uid>` under `TMPDIR`. `<uid>` is the numeric user id of the process. When `TMPDIR` is unset, the root is under `/tmp`.

```
$TMPDIR/laconiq-corridor-<uid>/
```

| File | Directory mode | File mode |
| --- | --- | --- |
| `approvals/ticket-<ticketId>.json` | `approvals` is `0700` | `0600` on create |
| `session-<sessionId>.json` | the storage root is `0700` | `0600` on write |
| `session-lock-<sessionId>.json` | the lock writer leaves the directory mode to the code that created the root | `0600` after each write |
| `audit.jsonl` | `0700` when the audit emitter creates a missing root | `0600` on each append |

Owner checks use `getuid()`, except the audit file and its directory, which use `AuditEmitter.expectedUid`. That value defaults to `getuid()`.

## Tickets

Each ticket is one JSON file:

`$TMPDIR/laconiq-corridor-<uid>/approvals/ticket-<ticketId>.json`

A ticket id from `createTicket` is a UUID string. `validateTicketId` accepts 1 to 64 characters from letters, digits, `-`, and `_`.

`Sources/LaconiqCore/Persistence/ApprovalStore.swift` owns these modes. `ensureDirectorySecurity` runs from `init`, from `createTicket`, and from list and purge. When `approvals` is missing, `createDirectory` requests POSIX mode `0700`. After that, `lstat` must see a real directory: a symbolic link is rejected, and any other non-directory is rejected. The directory uid must be `getuid()`. When the mode is anything besides `0700`, the code calls `chmod` with `S_IRWXU` (`0700`). The result of that `chmod` is ignored.

`createTicket` opens a temporary file beside the final name with `O_WRONLY | O_CREAT | O_EXCL` and mode `S_IRUSR | S_IWUSR` (`0600`), then calls `fchmod` with `0600`. When `fstat` succeeds, the temporary file uid must be `getuid()`. After `rename` to `ticket-<ticketId>.json`, the code calls `chmod` with `0600`. The results of `fchmod` and that final `chmod` are ignored.

Approve, reject, consume, and invalidate reopen the ticket with `O_RDWR`, take an exclusive `flock`, and rewrite the bytes. They leave the mode as it is. `getTicket` rejects a symbolic link and a uid other than `getuid()`. It leaves the mode unread.

`DesktopService` in `Sources/LaconiqCore/Service/DesktopService.swift` constructs `ApprovalStore()` unless a store is passed in, so this directory check runs at service startup. The MCP path in `Sources/laconiq-corridor/main.swift` and the terminal path in `Sources/LaconiqCore/CLI/CLIRunner.swift` both construct that service.

## Locators

Locators for one session share one JSON file:

`$TMPDIR/laconiq-corridor-<uid>/session-<sessionId>.json`

`<sessionId>` is 1 to 64 characters from letters, digits, `-`, and `_`. The default session id is `default`.

`Sources/LaconiqCore/Persistence/ReferenceStore.swift` keeps the storage root at mode `0700`. `ensureStorageDirectoryExists` runs from save, session load, sweep, list, and from `writeSessionRecordAtomic`. A symbolic link is rejected. A path that is not a directory is rejected. The directory uid must be `getuid()`.

When the root is missing, `mkdir` uses mode `0700`, and a following `chmod` sets `0700` again. The result of that `chmod` is ignored. The new directory still has to be owned by `getuid()`.

When the root already exists and the mode is anything besides `0700`, `chmod` sets `0700`. If that `chmod` fails, the call throws `ReferenceStoreError.insecureDirectoryPermissions`. The message prints the mode it found as `0o%04o` and the words `expected 0700`.

`writeSessionRecordAtomic` opens a temporary file with `O_CREAT | O_WRONLY | O_EXCL` and mode `0600`, then calls `fchmod` with `0600`. When `fstat` succeeds, the temporary file uid must be `getuid()`. After `rename` onto `session-<sessionId>.json`, a mode other than `0600` is passed to `chmod` with `0600`. The result of that `chmod` is ignored.

`readSessionRecord` rejects a symbolic link, a path that is not a regular file, and a uid other than `getuid()`. When any group or other bit is set (`mode & 077` is nonzero), the read calls `chmod` with `0600`. If that `chmod` fails, it throws `ReferenceStoreError.insecureFilePermissions`. The message prints the mode it found as `0o%04o` and the words `expected 0600`. An owner-only mode other than `0600` stays in place on read.

`ReferenceStore` init records the directory URL and creates nothing. `mkdir` runs from `ensureStorageDirectoryExists` the first time that function finds the root missing.

## Locks

Each session lock is one JSON file:

`$TMPDIR/laconiq-corridor-<uid>/session-lock-<sessionId>.json`

`Sources/LaconiqCore/Governance/SessionLockManager.swift` writes that file from `acquireLock`, `releaseLock`, `initiateTakeover`, and `releaseTakeover`. `writeUnlocked` uses `Data.write(to:options:)` with `.atomic`, then calls `chmod` with `0600`. The result of that `chmod` is ignored. `getStatus` reads the file and leaves its mode as it is.

The lock writer sets the file mode only. It calls neither `mkdir` nor `chmod` on the storage root. `DesktopService` passes `referenceStore.configuration.baseDirectory`, so the lock file sits in the same directory as `session-<sessionId>.json`.

That root is mode `0700` once locator code has run `ensureStorageDirectoryExists`, or once the audit emitter has created a missing root. On the MCP launch, `AuditEmitter()` runs before `DesktopService`, and a missing root is created there. A terminal command constructs `DesktopService` and leaves `AuditEmitter` unconstructed. `ApprovalStore` still creates `approvals` at startup and keeps that directory at `0700`. The root's own mode is applied when locator code next runs `ensureStorageDirectoryExists`.

## Audit files

The audit file is one JSONL file:

`$TMPDIR/laconiq-corridor-<uid>/audit.jsonl`

`Sources/LaconiqCore/Governance/AuditEmitter.swift` is the writer. The MCP branch of `Sources/laconiq-corridor/main.swift` constructs `AuditEmitter()`. The terminal command path leaves it unconstructed.

`ensureDirectorySecurity` runs in `init` and at the start of every `emit`, on the parent of `audit.jsonl`. A missing directory is created with POSIX mode `0700`. An existing path is rejected when `lstat` shows a symbolic link, and when its uid differs from `expectedUid`. The function leaves the mode of an existing path as it is.

`emit` opens `audit.jsonl` with `O_RDWR | O_CREAT | O_APPEND` and mode `S_IRUSR | S_IWUSR` (`0600`), then calls `fchmod` with `0600`. The result of that `fchmod` is ignored. `fstat` must show a regular file owned by `expectedUid`. The emitter then takes an exclusive `flock` around the append. That `flock` is the write lock on the audit file. The permission bits come from the `open` mode and the `fchmod` to `0600`.

`verifyAuditLogIntegrity` reads `audit.jsonl` with `Data(contentsOf:)` and leaves its mode as it is.
