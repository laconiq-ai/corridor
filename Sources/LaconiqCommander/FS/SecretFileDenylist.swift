import Foundation
import LaconiqCore

/// Fail-closed credential and secret path denylist for LaconIQ Corridor Phase 4.
public enum SecretFileDenylist {
    private static let exactBasenames: Set<String> = [
        ".env",
        ".netrc",
        ".npmrc",
        ".pypirc",
        "credentials",
        "credentials.json",
        "cookies",
        "cookies-journal",
        "login data",
        "web data",
        "cookies.sqlite",
        "key4.db",
        "logins.json",
        "token_secret.key",
        "device_identity.json",
        "paired_operators.json",
    ]

    private static let strictComponentExactNames: Set<String> = [
        ".env",
        ".netrc",
        ".npmrc",
        ".pypirc",
        "credentials.json",
        "cookies-journal",
        "login data",
        "web data",
        "cookies.sqlite",
        "key4.db",
        "logins.json",
        "token_secret.key",
        "device_identity.json",
        "paired_operators.json",
    ]

    private static let blockedBasenamePrefixes: [String] = [
        ".env.",
        "id_rsa",
        "id_ed25519",
        "id_ecdsa",
        "id_dsa",
    ]

    private static let blockedBasenameSuffixes: [String] = [
        ".pem",
        ".p12",
        ".pfx",
        ".key",
        ".jks",
        ".keystore",
        ".kdbx",
    ]

    private static let blockedSingleSegments: Set<String> = [
        ".ssh",
        ".gnupg",
        ".aws",
        ".kube",
        "keychains",
        "safari",
    ]

    private static let blockedSegmentPairs: Set<String> = [
        ".docker/config.json",
        ".config/gcloud",
        ".config/gh",
        ".config/laconiq-corridor",
        ".laconiq/corridor",
        "application support/firefox",
    ]

    private static let blockedSegmentTriples: Set<String> = [
        "application support/google/chrome",
    ]

    public static func isDenied(path: String) -> Bool {
        if path.utf8.contains(0) {
            return true
        }
        if matchesPathVariant(path) {
            return true
        }
        if path.contains("\\") {
            let slashNormalized = path.replacingOccurrences(of: "\\", with: "/")
            if matchesPathVariant(slashNormalized) {
                return true
            }
        }
        return false
    }

    public static func assertAllowed(path: String) throws {
        if isDenied(path: path) {
            throw CommanderError.fsSecretDenylist()
        }
    }

    private static func matchesPathVariant(_ candidate: String) -> Bool {
        let rawSegments = candidate
            .split(separator: "/", omittingEmptySubsequences: true)
            .map(String.init)
            .filter { $0 != "." }
        guard !rawSegments.isEmpty else {
            return false
        }
        let nfcSegments = rawSegments.map(normalizeNFC)
        let nfdSegments = rawSegments.map(normalizeNFD)
        return matchesNormalizedSegments(nfcSegments) || matchesNormalizedSegments(nfdSegments)
    }

    private static func normalizeNFC(_ value: String) -> String {
        value.precomposedStringWithCanonicalMapping
            .lowercased()
            .precomposedStringWithCanonicalMapping
    }

    private static func normalizeNFD(_ value: String) -> String {
        value.decomposedStringWithCanonicalMapping
            .lowercased()
            .decomposedStringWithCanonicalMapping
    }

    private static func matchesNormalizedSegments(_ segments: [String]) -> Bool {
        guard let lastSegment = segments.last else {
            return false
        }
        if matchesAnyBasenameRule(lastSegment) {
            return true
        }
        if let effectiveLeaf = segments.last(where: { $0 != ".." }),
           matchesAnyBasenameRule(effectiveLeaf) && lastSegment == ".." {
            return true
        }
        for segment in segments {
            if blockedSingleSegments.contains(segment)
                || matchesStrictComponentRule(segment)
                || isCorridorRuntimeDir(segment) {
                return true
            }
        }
        if segments.count >= 2 {
            for idx in 0..<(segments.count - 1) {
                if blockedSegmentPairs.contains(segments[idx] + "/" + segments[idx + 1]) {
                    return true
                }
            }
        }
        if segments.count >= 3 {
            for idx in 0..<(segments.count - 2) {
                if blockedSegmentTriples.contains(segments[idx] + "/" + segments[idx + 1] + "/" + segments[idx + 2]) {
                    return true
                }
            }
        }
        return false
    }

    private static func matchesAnyBasenameRule(_ name: String) -> Bool {
        exactBasenames.contains(name) || matchesPrefixOrSuffixGlob(name)
    }

    private static func matchesStrictComponentRule(_ name: String) -> Bool {
        strictComponentExactNames.contains(name) || matchesPrefixOrSuffixGlob(name)
    }

    private static func matchesPrefixOrSuffixGlob(_ name: String) -> Bool {
        blockedBasenamePrefixes.contains { name.hasPrefix($0) } ||
            blockedBasenameSuffixes.contains { name.hasSuffix($0) }
    }

    private static func isCorridorRuntimeDir(_ segment: String) -> Bool {
        let prefix = "laconiq-corridor-"
        guard segment.hasPrefix(prefix) else { return false }
        let suffix = segment.dropFirst(prefix.count)
        return !suffix.isEmpty && suffix.allSatisfy { $0 >= "0" && $0 <= "9" }
    }
}
