import Darwin
import Dispatch
import Foundation

public enum QuotaCollector {
    private static let requests = Data("""
        {"jsonrpc":"2.0","id":1,"method":"initialize","params":{"clientInfo":{"name":"ai-quota-bar","version":"1.0"}}}
        {"jsonrpc":"2.0","id":2,"method":"account/rateLimits/read","params":{}}

        """.utf8)

    public static func collect(_ provider: Provider) async -> Result<Quota, CollectionError> {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .utility).async {
                continuation.resume(returning: collectBlocking(provider))
            }
        }
    }

    private static func collectBlocking(_ provider: Provider) -> Result<Quota, CollectionError> {
        do {
            let executable = try resolve(provider)
            switch provider {
            case .chatGPT:
                let reply = try CLI.run(executable, ["app-server"], input: requests,
                                        matchingLine: QuotaParser.isRateLimitsResponse)
                return .success(try QuotaParser.codex(reply))
            case .antigravity:
                let reply = try CLI.run(executable, ["usage", "--json"])
                return .success(try QuotaParser.antigravity(reply))
            }
        } catch let error as CollectionError {
            return .failure(error)
        } catch {
            return .failure(.invalidResponse)
        }
    }

    private static func resolve(_ provider: Provider) throws -> String {
        let name = provider == .chatGPT ? "codex" : "agy"
        let home = FileManager.default.homeDirectoryForCurrentUser
        var candidates = [
            home.appendingPathComponent(".local/bin/\(name)").path,
            "/opt/homebrew/bin/\(name)",
            "/usr/local/bin/\(name)"
        ]
        if provider == .chatGPT {
            candidates.insert("/Applications/ChatGPT.app/Contents/Resources/codex-cli/bin/codex", at: 0)
        }

        let files = FileManager.default
        if let path = candidates.first(where: files.isExecutableFile(atPath:)) { return path }
        if let output = try? CLI.run("/bin/zsh", ["-lc", "which \(name)"], timeout: 3),
           let path = String(decoding: output, as: UTF8.self).split(whereSeparator: \.isNewline)
            .map(String.init).last(where: { $0.hasPrefix("/") && files.isExecutableFile(atPath: $0) }) {
            return path
        }
        throw CollectionError.cliMissing
    }
}

private enum CLI {
    static func run(
        _ executable: String,
        _ arguments: [String],
        input: Data? = nil,
        timeout: TimeInterval = 15,
        matchingLine: ((Data) -> Bool)? = nil
    ) throws -> Data {
        let process = Process()
        let output = Pipe()
        let reader = output.fileHandleForReading
        defer { try? reader.close() }

        let inputPipe = input.map { _ in Pipe() }
        let writer = inputPipe?.fileHandleForWriting
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.currentDirectoryURL = FileManager.default.homeDirectoryForCurrentUser
        process.standardInput = inputPipe.map { $0 as Any } ?? FileHandle.nullDevice
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice

        // Queue the two small requests before launching and keep stdin open for app-server.
        if let input { try writer?.write(contentsOf: input) }
        do {
            try process.run()
        } catch {
            try? writer?.close()
            throw CollectionError.launchFailed
        }
        defer {
            try? writer?.close()
            if process.isRunning { _ = Darwin.kill(process.processIdentifier, SIGKILL) }
            process.waitUntilExit()
        }

        let deadline = ProcessInfo.processInfo.systemUptime + timeout
        let fd = reader.fileDescriptor
        var pollFD = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
        var buffer = [UInt8](repeating: 0, count: 8192)
        var data = Data()
        var scanOffset = 0

        while ProcessInfo.processInfo.systemUptime < deadline {
            let ready = Darwin.poll(&pollFD, 1, 100)
            if ready < 0 && errno != EINTR { throw CollectionError.commandFailed }
            guard ready > 0 else { continue }
            let count = buffer.withUnsafeMutableBytes { Darwin.read(fd, $0.baseAddress, $0.count) }
            if count < 0 {
                if errno == EINTR { continue }
                throw CollectionError.commandFailed
            }
            if count == 0 {
                if let matchingLine {
                    if !data.isEmpty && matchingLine(data) { return data }
                    try waitForExit(process, before: deadline)
                    throw process.terminationStatus == 0 ? CollectionError.invalidResponse : .commandFailed
                }
                try waitForExit(process, before: deadline)
                guard process.terminationStatus == 0 else { throw CollectionError.commandFailed }
                return data
            }

            data.append(contentsOf: buffer.prefix(count))
            guard data.count <= 4 * 1024 * 1024 else { throw CollectionError.invalidResponse }
            if let matchingLine {
                while let end = data.dropFirst(scanOffset).firstIndex(of: 0x0A) {
                    let line = data.prefix(upTo: end)
                    if matchingLine(line) { return line }
                    data.removeSubrange(...end)
                    scanOffset = 0
                }
                scanOffset = data.count
            }
        }
        throw CollectionError.timedOut
    }

    private static func waitForExit(_ process: Process, before deadline: TimeInterval) throws {
        while process.isRunning {
            guard ProcessInfo.processInfo.systemUptime < deadline else { throw CollectionError.timedOut }
            Thread.sleep(forTimeInterval: 0.01)
        }
        process.waitUntilExit()
    }
}
