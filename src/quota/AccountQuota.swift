import Foundation

/// Supplemental, read-only query through the same desktop app's bundled CLI.
/// No shell, credentials, or conversation content are needed by the pet.
struct AccountQuota {
    let executable: URL

    static func bundled(in app: URL?) -> AccountQuota? {
        guard let resources = app?.appendingPathComponent("Contents/Resources") else { return nil }
        for path in ["codex-cli/CodexCLI.app/Contents/MacOS/codex", "codex"] {
            let url = resources.appendingPathComponent(path)
            if FileManager.default.isExecutableFile(atPath: url.path) { return AccountQuota(executable: url) }
        }
        return nil
    }

    private struct Response: Decodable {
        struct Result: Decodable {
            struct Bucket: Decodable {
                struct Window: Decodable {
                    let windowDurationMins: Int?
                    let usedPercent: Double
                    let resetsAt: Int64?
                }
                let limitId: String?
                let primary: Window?
                let secondary: Window?
            }
            let rateLimits: Bucket?
            let rateLimitsByLimitId: [String: Bucket]?
        }
        let id: Int
        let result: Result
    }

    static func parse(_ line: Data, requested: Date) -> QuotaReading? {
        guard let reply = try? JSONDecoder().decode(Response.self, from: line), reply.id == 2 else { return nil }
        let result = reply.result
        let bucket = result.rateLimitsByLimitId?["codex"] ?? result.rateLimits
        guard let bucket, bucket.limitId == "codex" ||
                (bucket.limitId == nil && result.rateLimitsByLimitId?["codex"] != nil) else { return nil }
        return QuotaReading.snapshot(at: requested, windows: [bucket.primary, bucket.secondary].compactMap { $0 }
            .map { ($0.windowDurationMins, $0.usedPercent, $0.resetsAt) })
    }

    // Run off the file monitor queue. Shut down the child on EOF, error or timeout.
    func read(requested: Date) -> QuotaReading? {
        let process = Process(), input = Pipe(), output = Pipe()
        process.executableURL = executable
        process.arguments = ["app-server", "--listen", "stdio://"]
        process.currentDirectoryURL = FileManager.default.homeDirectoryForCurrentUser
        // A CLI that exits during the handshake must not close the pet.
        _ = fcntl(input.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
        process.standardInput = input
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
            let timeout = DispatchWorkItem {
                if process.isRunning { process.terminate() }
            }
            DispatchQueue.global().asyncAfter(deadline: .now() + 8, execute: timeout)
            defer {
                timeout.cancel()
                try? input.fileHandleForWriting.close()
                try? output.fileHandleForReading.close()
                if process.isRunning { process.terminate() }
            }
            func send(_ message: String) throws {
                try input.fileHandleForWriting.write(contentsOf: Data((message + "\n").utf8))
            }
            try send(#"{"method":"initialize","id":1,"params":{"clientInfo":{"name":"nya_companion","title":"NyaCompanion","version":"1.6.8"}}}"#)
            var lines = RolloutLines(), initialized = false
            var total = 0
            while true {
                let data = output.fileHandleForReading.availableData
                guard !data.isEmpty else { return nil }
                total += data.count
                guard total <= 1024 * 1024 else { return nil }
                var response: Data?
                lines.append(data) { line in
                    if let json = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
                       json["id"] as? Int == (initialized ? 2 : 1) { response = line }
                }
                guard let response else { continue }
                if initialized { return Self.parse(response, requested: requested) }
                guard let reply = try JSONSerialization.jsonObject(with: response) as? [String: Any],
                      reply["result"] != nil else { return nil }
                initialized = true
                try send(#"{"method":"initialized"}"#)
                try send(#"{"method":"account/rateLimits/read","id":2,"params":{"excludeResetCreditDetails":true}}"#)
            }
        } catch { return nil }
    }
}
