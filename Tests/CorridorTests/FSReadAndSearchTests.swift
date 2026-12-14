import Foundation
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif
import LaconiqCore
import LaconiqCommander

public func registerFSReadAndSearchTests(_ runner: TestRunner) {
    runner.run("FSReadAndSearchService reads UTF-8/base64 slices, enforces 2 MiB cap, hides secrets in list/stat, and searches cleanly") {
        try withTempDir { dir in
            let root = dir.appendingPathComponent("proj", isDirectory: true)
            let sub = root.appendingPathComponent("src", isDirectory: true)
            try FileManager.default.createDirectory(at: sub, withIntermediateDirectories: true)

            let codeFile = sub.appendingPathComponent("App.swift")
            try Data("import Foundation\nlet greeting = \"LaconIQ\"\n".utf8).write(to: codeFile)

            let binFile = sub.appendingPathComponent("blob.bin")
            try Data([0x00, 0xFF, 0x10, 0x20]).write(to: binFile)

            let envFile = root.appendingPathComponent(".env")
            try Data("API_SECRET=123\n".utf8).write(to: envFile)

            let symlinkPath = sub.appendingPathComponent("link.swift").path
            _ = symlink(codeFile.path, symlinkPath)

            let jail = try PathJail(allowRoots: [root.path])
            let service = FSReadAndSearchService(jail: jail)

            // UTF-8 read & slice
            let fullRead = try service.readFile(path: "src/App.swift")
            try checkEqual(fullRead.encoding, "utf-8")
            try check(fullRead.content.contains("LaconIQ"))
            let sliceRead = try service.readFile(path: "src/App.swift", offset: 0, length: 6)
            try checkEqual(sliceRead.content, "import")
            try check(sliceRead.truncated)

            // Binary base64 fallback
            let binRead = try service.readFile(path: "src/blob.bin")
            try checkEqual(binRead.encoding, "base64")
            try checkEqual(Data(base64Encoded: binRead.content), Data([0x00, 0xFF, 0x10, 0x20]))

            // > 2 MiB cap enforced
            try checkThrows({
                try service.readFile(path: "src/App.swift", offset: 0, length: 3 * 1024 * 1024)
            }, as: CommanderError.self) { err in
                try checkEqual(err.code, .resourceCapExceeded)
            }

            // Secret stat blocked before leaking metadata
            try checkThrows({ try service.statPath(path: ".env") }, as: CommanderError.self) { err in
                try checkEqual(err.code, .fsSecretDenylist)
            }

            // List hides .env and skips symlinks
            let listed = try service.listDirectory(path: ".", maxDepth: 4)
            let relPaths = listed.entries.map(\.relativePath)
            try check(relPaths.contains("src/App.swift"))
            try check(!relPaths.contains(".env"))
            try check(!relPaths.contains("src/link.swift"))

            // Search finds code match while skipping .env and binary blob
            let search = try service.searchFiles(path: ".", pattern: "LaconIQ")
            try checkEqual(search.matches.count, 1)
            try checkEqual(search.matches.first?.relativePath, "src/App.swift")
            try checkEqual(search.matches.first?.lineNumber, 2)

            let secretSearch = try service.searchFiles(path: ".", pattern: "API_SECRET")
            try checkEqual(secretSearch.matches.count, 0)
        }
    }
}
