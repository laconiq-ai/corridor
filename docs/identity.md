# Identity

People read **LaconIQ Corridor**.

`CorridorIdentity` is the public enum in `Sources/LaconiqCore/CorridorIdentity.swift`. The comment on the enum states the naming rule for the constants below.

```swift
/// Public names for the free local tool. The display name has a space.
/// The package id, MCP server name, and storage directory use a hyphen.
/// The typed command is `corridor`.
public enum CorridorIdentity {
```

The enum declares eight constants and three functions.

## Constants

```swift
public static let displayName = "LaconIQ Corridor"
public static let packageId = "laconiq-corridor"
/// MCP `serverInfo.version`. `corridor version` reports this with the handshake.
public static let version = "1.3.2"
public static let command = "corridor"
public static let appId = "com.laconiq.corridor"
public static let page = "https://corridor.laconiq.ai"

/// Handshake shown to users: package id and version (`laconiq-corridor 1.3.2`).
public static let handshake = "\(packageId) \(version)"

/// One lifetime for approval tickets and element locators: 15 minutes.
public static let expiryWindow: TimeInterval = 900
```

`displayName` is `LaconIQ Corridor`.

`packageId` is `laconiq-corridor`.

`version` is `1.3.2`. The comment on that constant says it is the MCP `serverInfo.version`, and that `corridor version` reports this value with the handshake.

`command` is `corridor`.

`appId` is `com.laconiq.corridor`.

`page` is `https://corridor.laconiq.ai`.

`handshake` is the expression `"\(packageId) \(version)"`. That is `packageId`, one space, and `version`, so the value is `laconiq-corridor 1.3.2`. The comment on that constant says the handshake shown to users is the package id and version (`laconiq-corridor 1.3.2`).

`expiryWindow` is a `TimeInterval` with the value `900`. The comment on that constant says this is one lifetime for approval tickets and element locators: 15 minutes.

## Functions

### storageDirectoryName

```swift
public static func storageDirectoryName(uid: uid_t = getuid()) -> String {
    "\(packageId)-\(uid)"
}
```

`uid` defaults to `getuid()`. The returned string is `packageId`, a hyphen, and that uid.

### storageDirectoryURL

```swift
public static func storageDirectoryURL(uid: uid_t = getuid()) -> URL {
    let tmpDir = ProcessInfo.processInfo.environment["TMPDIR"] ?? "/tmp"
    return URL(fileURLWithPath: tmpDir, isDirectory: true)
        .appendingPathComponent(storageDirectoryName(uid: uid), isDirectory: true)
}
```

`uid` defaults to `getuid()`. The function reads `TMPDIR` from `ProcessInfo.processInfo.environment`. When that lookup is nil, it uses `/tmp`. It returns a directory URL for that path and appends `storageDirectoryName(uid:)` as a directory component.

### approveInstruction

```swift
public static func approveInstruction(ticketId: String) -> String {
    "A person runs '\(command) approve \(ticketId)' in a terminal, then retries the same action with approval_ticket."
}
```

The exact string in `approveInstruction` is:

`A person runs '\(command) approve \(ticketId)' in a terminal, then retries the same action with approval_ticket.`

`command` is the constant `corridor`. The function inserts the `ticketId` argument after `approve `, inside the single quotes. A call returns:

`A person runs 'corridor approve <ticketId>' in a terminal, then retries the same action with approval_ticket.`
