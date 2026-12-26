import Foundation
import Testing
@testable import NyaCompanion

struct QuotaTests {
    private func record(_ percent: Double, at date: Date, id: String = "codex", minutes: Int = 300,
                        reset: Date? = nil) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let stamp = formatter.string(from: date)
        let deadline = Int((reset ?? date.addingTimeInterval(7200)).timeIntervalSince1970)
        return """
        {"timestamp":"\(stamp)","type":"event_msg","payload":{"type":"token_count","info":null,"rate_limits":{"limit_id":"\(id)","primary":{"used_percent":\(percent),"window_minutes":\(minutes),"resets_at":\(deadline)},"secondary":{"used_percent":43,"window_minutes":10080,"resets_at":\(deadline)}}}}
        """ + "\n"
    }

    @Test func remainingAndBoundaries() throws {
        let decoder = RolloutDecoder()
        let now = Date()
        for (used, expected) in [(76.0,"24%"), (0,"100%"), (100,"0%"), (99.7,"<1%"), (0.3,"99%"), (32.2,"68%")] {
            let value = try #require(decoder.quota(from: Data(record(used, at: now).utf8)))
            #expect(value.label == expected)
            #expect(abs(value.fraction - (1 - used / 100)) < 0.00001)
        }
    }

    @Test func rejectsOtherLimitsAndInvalidData() {
        let decoder = RolloutDecoder()
        let now = Date()
        let good = record(76, at: now)
        for line in [record(55, at: now, id: "model_specific"), record(21, at: now, minutes: 10080),
                     record(-1, at: now), record(102, at: now), record(76, at: now, reset: now.addingTimeInterval(-60)),
                     record(76, at: now, reset: now.addingTimeInterval(86400)), "{",
                     good.replacingOccurrences(of: "event_msg", with: "response_item"),
                     good.replacingOccurrences(of: "76.0", with: "true"),
                     good.replacingOccurrences(of: "token_count", with: "task_complete")] {
            #expect(decoder.quota(from: Data(line.utf8)) == nil)
        }
        let second = good.replacingOccurrences(of: "300,", with: "1440,").replacingOccurrences(of: "10080,", with: "300,")
        #expect(decoder.quota(from: Data(second.utf8))?.label == "57%")
    }

    @Test func expiresAtResetAndFormatsMidnight() throws {
        let start = Calendar.current.startOfDay(for: Date())
        let reading = QuotaReading(reported: start.addingTimeInterval(-1800),
                                   reset: start.addingTimeInterval(3600), used: 29)
        let before = QuotaDisplay(reading, at: reading.reported)
        #expect(before.title.contains("71%"))
        #expect(before.detail.contains("明天 01:00"))
        #expect(QuotaDisplay(reading, at: start).detail.hasPrefix("01:00"))
        #expect(QuotaDisplay(reading, at: reading.reset) == QuotaDisplay(nil, at: start))
    }

    @Test func startupChoosesNewestAndFollowsNewReports() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let sessions = root.appendingPathComponent("sessions")
        try FileManager.default.createDirectory(at: sessions, withIntermediateDirectories: true)
        let now = Date()
        func write(_ id: String, _ text: String, source: String = "\"vscode\"") throws -> URL {
            let file = sessions.appendingPathComponent("rollout-\(id).jsonl")
            let header = """
            {"type":"session_meta","payload":{"id":"\(id)","originator":"Codex Desktop","source":\(source)}}
            """
            try Data((header + "\n" + text).utf8).write(to: file)
            try FileManager.default.setAttributes([.modificationDate: now.addingTimeInterval(-600)], ofItemAtPath: file.path)
            return file
        }
        let main = try write("main", record(20, at: now.addingTimeInterval(-1000)))
        _ = try write("child", record(64, at: now.addingTimeInterval(-800)), source: #"{"subagent":{"other":"task"}}"#)
        _ = try write("other", record(95, at: now.addingTimeInterval(-900)))
        let initial = DispatchSemaphore(value: 0), updated = DispatchSemaphore(value: 0)
        let quit = DispatchSemaphore(value: 0)
        let monitor = RolloutMonitor(sessions: sessions, inbox: ApprovalInbox(directory: root), quota: { display in
            switch display?.usage?.label {
            case "36%": initial.signal()
            case "87%": updated.signal()
            case nil where display == nil: quit.signal()
            default: Issue.record("Unexpected quota")
            }
        }, output: { _ in })
        monitor.start(desktopLaunchedAt: now.addingTimeInterval(-60))
        defer { monitor.stop() }
        try #require(initial.wait(timeout: .now() + 3) == .success)
        let handle = try FileHandle(forWritingTo: main)
        try handle.seekToEnd()
        let append = record(13, at: now) + record(81, at: now.addingTimeInterval(-300))
            + record(42, at: now, id: "other")
        try handle.write(contentsOf: Data(append.utf8))
        try handle.close()
        try #require(updated.wait(timeout: .now() + 5) == .success)
        monitor.desktopChanged(launchedAt: nil, pid: nil)
        try #require(quit.wait(timeout: .now() + 2) == .success)
    }
}

extension QuotaTests {
    @Test func accountQuotaSelectsFiveHourCodexBucket() throws {
        let now = Date(timeIntervalSince1970: 1000)
        let reply = #"{"id":2,"result":{"rateLimits":{"limitId":"premium","primary":{"windowDurationMins":300,"resetsAt":1200,"usedPercent":90}},"rateLimitsByLimitId":{"codex":{"primary":{"windowDurationMins":300,"resetsAt":3600,"usedPercent":72},"secondary":{"windowDurationMins":10080,"resetsAt":100000,"usedPercent":31}}}}}"#
        let reading = try #require(AccountQuota.parse(Data(reply.utf8), requested: now))
        #expect(reading.label == "28%")
        #expect(reading.weeklyUsed == 31)
        #expect(AccountQuota.parse(Data(reply.utf8), requested: reading.reset) == nil)
        for invalid in [reply.replacingOccurrences(of: "codex", with: "other"),
                        reply.replacingOccurrences(of: "72", with: "120"),
                        reply.replacingOccurrences(of: "300", with: "1440"),
                        #"{"id":2,"error":{"code":-32603}}"#] {
            #expect(AccountQuota.parse(Data(invalid.utf8), requested: now) == nil)
        }
    }

    @Test func inspectionAndResetReadWithoutAnotherTurn() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let first = DispatchSemaphore(value: 0), second = DispatchSemaphore(value: 0)
        var reads = 0
        let monitor = RolloutMonitor(sessions: root, inbox: ApprovalInbox(directory: root), readAccount: { now in
            reads += 1
            return QuotaReading(reported: now, reset: now.addingTimeInterval(reads == 1 ? 0.6 : 7200),
                                used: reads == 1 ? 100 : 2)
        }, quota: { display in
            if display?.usage?.used == 100 { first.signal() }
            if display?.dial == "98%" { second.signal() }
        }, output: { _ in })
        monitor.start(desktopLaunchedAt: Date().addingTimeInterval(-5))
        defer { monitor.stop() }
        monitor.inspectingQuota(true)
        try #require(first.wait(timeout: .now() + 2) == .success)
        monitor.inspectingQuota(false)
        try #require(second.wait(timeout: .now() + 3) == .success)
        #expect(reads == 2)
    }

    @Test func slowAccountDoesNotBlockOrReplaceFinalChildReport() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let file = root.appendingPathComponent("rollout-child.jsonl")
        let header = #"{"type":"session_meta","payload":{"id":"child","originator":"Codex Desktop","source":{"subagent":{"other":"task"}}}}"#
        try Data((header + "\n").utf8).write(to: file)
        let started = DispatchSemaphore(value: 0), release = DispatchSemaphore(value: 0)
        let local = DispatchSemaphore(value: 0), stale = DispatchSemaphore(value: 0)
        let monitor = RolloutMonitor(sessions: root, inbox: ApprovalInbox(directory: root), readAccount: { now in
            started.signal()
            _ = release.wait(timeout: .now() + 3)
            return QuotaReading(reported: now, reset: now.addingTimeInterval(7200), used: 1)
        }, quota: { display in
            if display?.usage?.used == 100 { local.signal() }
            if display?.usage?.used == 1 { stale.signal() }
        }, output: { _ in })
        monitor.start(desktopLaunchedAt: Date().addingTimeInterval(-5))
        defer { release.signal(); monitor.stop() }
        monitor.inspectingQuota(true)
        try #require(started.wait(timeout: .now() + 2) == .success)
        let handle = try FileHandle(forWritingTo: file)
        try handle.seekToEnd()
        try handle.write(contentsOf: Data(record(100, at: Date().addingTimeInterval(0.01)).utf8))
        try handle.close()
        try #require(local.wait(timeout: .now() + 1) == .success)
        release.signal()
        #expect(stale.wait(timeout: .now() + 0.4) == .timedOut)
    }

    @Test func accountClientHandlesShortRepliesBeforeEOF() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        let stub = #"""
        #!/bin/sh
        read -r init || exit 1
        echo '{"id":1,"result":{}}'
        read -r initialized || exit 1
        read -r request || exit 1
        case "$request" in
            *account/rateLimits/read*) echo '{"id":2,"result":{"rateLimits":{"limitId":"codex","primary":{"windowDurationMins":300,"resetsAt":3000,"usedPercent":42}}}}' ;;
        esac
        read -r shutdown
        """#
        try Data(stub.utf8).write(to: url)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: url.path)
        let client = AccountQuota(executable: url)
        let reading = client.read(requested: Date(timeIntervalSince1970: 1000))
        #expect(reading?.label == "58%")
    }
}
