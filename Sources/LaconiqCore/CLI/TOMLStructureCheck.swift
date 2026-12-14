import Foundation

/// A strict structural reader for TOML 1.0 used before Corridor edits an existing Codex config as text.
/// It only accepts what it can positively recognise: comments, `[table]` and `[[array]]` headers with
/// bare or quoted dotted keys, and `key = value` pairs whose value is a string (basic, literal or
/// multi-line), integer, float, boolean, date/time, array or inline table. It refuses a key with no
/// value, an unterminated string, array or inline table, a malformed header, a duplicate table header and
/// a duplicate key in one table. Anything it refuses is skipped by `corridor up` and left untouched.
/// Basic strings accept only the TOML 1.0 escapes; keys and header parts are compared after decoding, so
/// `a`, `"a"` and `'a'` are the same key.
public struct TOMLStructureCheck {
    private let c: [Character]
    private var i = 0
    private var standardTables: Set<String> = []
    private var arrayTables: Set<String> = []
    private var currentTable = ""
    private var keysInTable: Set<String> = []
    /// Nesting of arrays and inline tables; deeper input is refused instead of recursing further.
    private var depth = 0
    public static let maxNestingDepth = 32
    private static let sep = "\u{1F}"

    public static func accepts(_ text: String) -> Bool {
        var reader = TOMLStructureCheck(c: Array(text))
        return reader.document()
    }

    private init(c: [Character]) { self.c = c }

    private var atEnd: Bool { i >= c.count }
    private var peek: Character? { atEnd ? nil : c[i] }
    private func peek(_ offset: Int) -> Character? { i + offset < c.count ? c[i + offset] : nil }

    private mutating func skipSpaces() {
        while let ch = peek, ch == " " || ch == "\t" { i += 1 }
    }

    private mutating func skipComment() {
        while let ch = peek, ch != "\n" { i += 1 }
    }

    private mutating func newline() -> Bool {
        if peek == "\n" { i += 1; return true }
        if peek == "\r" && peek(1) == "\n" { i += 2; return true }
        return false
    }

    /// Spaces, tabs, comments and newlines (inside arrays).
    private mutating func skipBlank() {
        while let ch = peek {
            if ch == " " || ch == "\t" || ch == "\n" { i += 1 }
            else if ch == "\r" && peek(1) == "\n" { i += 2 }
            else if ch == "#" { skipComment() }
            else { return }
        }
    }

    private mutating func document() -> Bool {
        while true {
            skipSpaces()
            if atEnd { return true }
            if peek == "#" { skipComment() }
            else if peek == "\n" || peek == "\r" { }
            else if peek == "[" { guard header() else { return false } }
            else { guard keyValue() else { return false } }
            skipSpaces()
            if peek == "#" { skipComment() }
            if atEnd { return true }
            guard newline() else { return false }
        }
    }

    private mutating func header() -> Bool {
        let isArray = peek(1) == "["
        i += isArray ? 2 : 1
        skipSpaces()
        guard let name = keyPath() else { return false }
        skipSpaces()
        if isArray {
            guard peek == "]", peek(1) == "]" else { return false }
            i += 2
            guard !standardTables.contains(name) else { return false }
            arrayTables.insert(name)
        } else {
            guard peek == "]" else { return false }
            i += 1
            guard !standardTables.contains(name), !arrayTables.contains(name) else { return false }
            standardTables.insert(name)
        }
        currentTable = name
        keysInTable = []
        return true
    }

    private mutating func keyValue() -> Bool {
        guard let key = keyPath() else { return false }
        guard !keysInTable.contains(key) else { return false }
        keysInTable.insert(key)
        skipSpaces()
        guard peek == "=" else { return false }
        i += 1
        skipSpaces()
        return value()
    }

    /// A dotted key: simple keys separated by `.` with optional spaces. Returns a normalised path.
    private mutating func keyPath() -> String? {
        var parts: [String] = []
        while true {
            guard let part = simpleKey() else { return nil }
            parts.append(part)
            skipSpaces()
            if peek == "." { i += 1; skipSpaces(); continue }
            return parts.joined(separator: Self.sep)
        }
    }

    private mutating func simpleKey() -> String? {
        guard let ch = peek else { return nil }
        if ch == "\"" || ch == "'" {
            return singleLineString(quote: ch)
        }
        let start = i
        while let k = peek, k.isASCII, k.isLetter || k.isNumber || k == "_" || k == "-" { i += 1 }
        return i > start ? String(c[start..<i]) : nil
    }

    /// Reads a one-line basic or literal string and returns its decoded content, or nil when it is
    /// unterminated or (basic strings only) carries an escape TOML 1.0 does not define.
    private mutating func singleLineString(quote: Character) -> String? {
        i += 1
        var out = ""
        while let ch = peek {
            if ch == "\n" || ch == "\r" { return nil }
            if quote == "\"" && ch == "\\" {
                guard let decoded = escape() else { return nil }
                out.append(decoded)
                continue
            }
            i += 1
            if ch == quote { return out }
            out.append(ch)
        }
        return nil
    }

    /// At a backslash in a basic string: consumes one TOML 1.0 escape and returns its character.
    private mutating func escape() -> Character? {
        guard let kind = peek(1) else { return nil }
        let simple: [Character: Character] = ["b": "\u{08}", "t": "\t", "n": "\n", "f": "\u{0C}", "r": "\r", "\"": "\"", "\\": "\\"]
        if let mapped = simple[kind] { i += 2; return mapped }
        let width: Int
        switch kind {
        case "u": width = 4
        case "U": width = 8
        default: return nil
        }
        guard i + 2 + width <= c.count else { return nil }
        let hex = String(c[(i + 2)..<(i + 2 + width)])
        guard hex.allSatisfy({ $0.isHexDigit }), let value = UInt32(hex, radix: 16),
              let scalar = Unicode.Scalar(value) else { return nil }
        i += 2 + width
        return Character(scalar)
    }

    private mutating func multiLineString(quote: Character) -> Bool {
        i += 3
        while !atEnd {
            if quote == "\"" && c[i] == "\\" {
                // Line-ending backslash: optional spaces or tabs, a newline, then any whitespace.
                var j = i + 1
                while j < c.count, c[j] == " " || c[j] == "\t" { j += 1 }
                if j < c.count, c[j] == "\n" || (c[j] == "\r" && j + 1 < c.count && c[j + 1] == "\n") {
                    i = j
                    while let ch = peek, ch == " " || ch == "\t" || ch == "\n" || ch == "\r" { i += 1 }
                    continue
                }
                guard escape() != nil else { return false }
                continue
            }
            if c[i] == quote && peek(1) == quote && peek(2) == quote {
                i += 3
                // Up to two more quote characters may belong to the content.
                var extra = 0
                while extra < 2 && peek == quote { i += 1; extra += 1 }
                return true
            }
            i += 1
        }
        return false
    }

    private mutating func value() -> Bool {
        guard let ch = peek else { return false }
        switch ch {
        case "\"", "'":
            if peek(1) == ch && peek(2) == ch { return multiLineString(quote: ch) }
            return singleLineString(quote: ch) != nil
        case "[":
            return array()
        case "{":
            return inlineTable()
        default:
            return scalar()
        }
    }

    private mutating func array() -> Bool {
        guard depth < Self.maxNestingDepth else { return false }
        depth += 1
        defer { depth -= 1 }
        i += 1
        skipBlank()
        if peek == "]" { i += 1; return true }
        while true {
            skipBlank()
            guard value() else { return false }
            skipBlank()
            if peek == "," {
                i += 1
                skipBlank()
                if peek == "]" { i += 1; return true }
                continue
            }
            if peek == "]" { i += 1; return true }
            return false
        }
    }

    private mutating func inlineTable() -> Bool {
        guard depth < Self.maxNestingDepth else { return false }
        depth += 1
        defer { depth -= 1 }
        i += 1
        skipSpaces()
        if peek == "}" { i += 1; return true }
        var keys: Set<String> = []
        while true {
            skipSpaces()
            guard let key = keyPath(), !keys.contains(key) else { return false }
            keys.insert(key)
            skipSpaces()
            guard peek == "=" else { return false }
            i += 1
            skipSpaces()
            guard value() else { return false }
            skipSpaces()
            if peek == "," { i += 1; continue }
            if peek == "}" { i += 1; return true }
            return false
        }
    }

    private static let scalarPatterns: [NSRegularExpression] = [
        "^(true|false)$",
        "^[+-]?(0|[1-9](_?[0-9])*)$",
        "^0x[0-9A-Fa-f](_?[0-9A-Fa-f])*$",
        "^0o[0-7](_?[0-7])*$",
        "^0b[01](_?[01])*$",
        "^[+-]?(0|[1-9](_?[0-9])*)(\\.[0-9](_?[0-9])*)?([eE][+-]?[0-9](_?[0-9])*)?$",
        "^[+-]?(inf|nan)$",
        "^[0-9]{4}-[0-9]{2}-[0-9]{2}([Tt ][0-9]{2}:[0-9]{2}:[0-9]{2}(\\.[0-9]+)?([Zz]|[+-][0-9]{2}:[0-9]{2})?)?$",
        "^[0-9]{2}:[0-9]{2}:[0-9]{2}(\\.[0-9]+)?$"
    ].compactMap { try? NSRegularExpression(pattern: $0) }

    private mutating func scalar() -> Bool {
        let stops: Set<Character> = [" ", "\t", ",", "]", "}", "#", "\n", "\r"]
        let start = i
        while let ch = peek, !stops.contains(ch) { i += 1 }
        // A local date followed by a space and a time is one date-time value.
        if i - start == 10, peek == " ", let d = peek(1), d.isASCII, d.isNumber {
            i += 1
            while let ch = peek, !stops.contains(ch) { i += 1 }
        }
        guard i > start else { return false }
        let token = String(c[start..<i])
        let range = NSRange(token.startIndex..., in: token)
        guard Self.scalarPatterns.contains(where: { $0.firstMatch(in: token, range: range) != nil }) else { return false }
        return Self.dateTimeFieldsInRange(token)
    }

    /// Range check for date and time tokens (other scalars pass through): month 1-12, day valid for the
    /// month including leap years, hour 0-23, minute 0-59, second 0-60, offset hours 0-23 and minutes 0-59.
    static func dateTimeFieldsInRange(_ token: String) -> Bool {
        let chars = Array(token)
        func num(_ from: Int, _ len: Int) -> Int? {
            guard from + len <= chars.count else { return nil }
            return Int(String(chars[from..<(from + len)]))
        }
        func validTime(at start: Int) -> Bool {
            guard let h = num(start, 2), let m = num(start + 3, 2), let sec = num(start + 6, 2) else { return false }
            guard (0...23).contains(h), (0...59).contains(m), (0...60).contains(sec) else { return false }
            // Optional fraction, then optional Z or +hh:mm / -hh:mm offset.
            var k = start + 8
            if k < chars.count, chars[k] == "." { k += 1; while k < chars.count, chars[k].isNumber { k += 1 } }
            if k < chars.count, chars[k] == "+" || chars[k] == "-" {
                guard let oh = num(k + 1, 2), let om = num(k + 4, 2), (0...23).contains(oh), (0...59).contains(om) else { return false }
            }
            return true
        }
        let isDate = chars.count >= 10 && chars[4] == "-" && chars[7] == "-"
        let isLocalTime = chars.count >= 8 && chars[2] == ":" && chars[5] == ":"
        if isDate {
            guard let y = num(0, 4), let mo = num(5, 2), let d = num(8, 2), (1...12).contains(mo) else { return false }
            let leap = (y % 4 == 0 && y % 100 != 0) || y % 400 == 0
            let days = [31, leap ? 29 : 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31][mo - 1]
            guard (1...days).contains(d) else { return false }
            return chars.count == 10 || validTime(at: 11)
        }
        if isLocalTime { return validTime(at: 0) }
        return true
    }
}
