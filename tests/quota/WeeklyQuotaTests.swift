import Foundation
import Testing
@testable import NyaCompanion

struct WeeklyQuotaTests {
    private let now = Date(timeIntervalSince1970: 1_704_067_201)
    private let weekly = Date(timeIntervalSince1970: 1_704_412_800)
    private let record = #"{"timestamp":"2024-01-01T00:00:00.000Z","type":"event_msg","payload":{"type":"token_count","rate_limits":{"limit_id":"codex","primary":{"used_percent":40,"window_minutes":300,"resets_at":1704074400},"secondary":{"used_percent":100,"window_minutes":10080,"resets_at":1704412800}}}}"#

    @Test func weekTriggersRestAndSurvivesShortReset() throws {
        let sample = try #require(RolloutDecoder().quota(from: Data(record.utf8)))
        #expect(sample.used == 40)
        let display = QuotaDisplay(sample, at: sample.reported)
        #expect(display.title.hasPrefix("周额度已用完"))
        #expect(!display.detail.contains("明天"))
        #expect(display.usage?.reset == weekly)
        var bag = Beanbag()
        bag.update(QuotaDisplay(nil, at: sample.reported), at: 0)
        bag.update(display, at: 1)
        #expect(bag.frame(at: 1, activity: .running, reduced: false) == nil)
        #expect(bag.frame(at: 2, activity: .idle, reduced: false) == .pauseTyping)
        #expect(bag.frame(at: 4, activity: .idle, reduced: false) == .resting)
        bag.update(QuotaDisplay(sample, at: sample.reset), at: 5)
        #expect(bag.frame(at: 5, activity: .idle, reduced: false) == .resting)
        bag.update(QuotaDisplay(sample, at: weekly), at: 6)
        #expect(bag.frame(at: 6, activity: .idle, reduced: false) == .stretch)
    }

    @Test func accountWeekAloneAndOverlappingResets() throws {
        let json = #"{"id":2,"result":{"rateLimits":{"limitId":"codex","primary":{"windowDurationMins":10080,"resetsAt":1704412800,"usedPercent":100}}}}"#
        let sample = try #require(AccountQuota.parse(Data(json.utf8), requested: now))
        #expect(sample.active(at: now)?.reset == weekly)
        #expect(sample.active(at: weekly) == nil)
        #expect(AccountQuota.parse(Data(json.utf8), requested: weekly) == nil)
        #expect(AccountQuota.parse(Data(json.replacingOccurrences(of: "codex", with: "premium").utf8), requested: now) == nil)
        for short in [100, 300] {
            let reading = QuotaReading(reported: now, reset: now.addingTimeInterval(Double(short)), used: 100,
                                       weeklyUsed: 100, weeklyReset: now.addingTimeInterval(200))
            let later = now.addingTimeInterval(Double(max(short,200)))
            #expect(reading.active(at: now)?.reset == later)
            #expect(reading.active(at: later) == nil)
        }
    }

    @Test func partialReportsPreserveWeekAndRecoveryClearsIt() throws {
        let snapshot = try #require(RolloutDecoder().quota(from: Data(record.utf8)))
        let later = snapshot.reported.addingTimeInterval(10)
        let partial = QuotaReading(reported: later, reset: snapshot.reset, used: 42)
        for order in [[snapshot, partial], [partial, snapshot]] {
            var tracker = QuotaTracker()
            for s in order { _ = tracker.accept(s, now: later) }
            #expect(tracker.reading?.active(at: later)?.reset == weekly)
            var recovered = partial
            recovered.weeklyUsed = 0
            recovered.weeklyReset = later.addingTimeInterval(604800)
            _ = tracker.accept(recovered, now: later)
            _ = tracker.accept(snapshot, now: later)
            #expect(tracker.reading?.active(at: later)?.used == 42)
        }
    }

    @Test func roundedWeekNeedsUnambiguousDenial() {
        let denied = Data(#"{"timestamp":"2024-01-01T00:00:01.000Z","type":"event_msg","payload":{"type":"task_complete","error":{"codex_error_info":"usage_limit_exceeded"}}}"#.utf8)
        let decoder = RolloutDecoder()
        let time = weekly.addingTimeInterval(-60)
        for used in [40, 99] {
            var t = QuotaTracker()
            let sample = record.replacingOccurrences(of: ":100,", with: ":99,").replacingOccurrences(of: ":40,", with: ":\(used),")
            _ = t.consume(Data(sample.utf8), decoder: decoder, now: time)
            #expect(t.reading?.weeklyUsed == 99)
            _ = t.consume(denied, decoder: decoder, now: time)
            #expect(t.reading?.weeklyUsed == (used == 40 ? 100 : 99))
        }
    }
}

extension WeeklyQuotaTests {
    @Test func restartRecoversWeekFromBeforeFiveHourCutoff() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let old = Date().addingTimeInterval(-86400)
        let short = Int(old.timeIntervalSince1970) + 3600
        let reset = short + 172800
        let stamp = ISO8601DateFormatter().string(from: old)
        let line = record.replacingOccurrences(of: "2024-01-01T00:00:00.000Z", with: stamp)
            .replacingOccurrences(of: "1704074400", with: String(short))
            .replacingOccurrences(of: "1704412800", with: String(reset))
        let header = #"{"type":"session_meta","payload":{"id":"archived","originator":"Codex Desktop","source":"desktop"}}"#
        let file = folder.appendingPathComponent("rollout-archived.jsonl")
        try Data((header + "\n" + line + "\n").utf8).write(to: file)
        try FileManager.default.setAttributes([.modificationDate: old], ofItemAtPath: file.path)
        let ready = DispatchSemaphore(value: 0)
        let monitor = RolloutMonitor(sessions: folder, inbox: ApprovalInbox(directory: folder), quota: { display in
            if display?.usage?.isWeekly == true && display?.usage?.reset.timeIntervalSince1970 == Double(reset) {
                ready.signal()
            }
        }, output: { _ in })
        monitor.start(desktopLaunchedAt: Date().addingTimeInterval(-10))
        defer { monitor.stop() }
        #expect(ready.wait(timeout: .now() + 3) == .success)
    }
}
