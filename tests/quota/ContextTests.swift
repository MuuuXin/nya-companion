import Foundation
import SQLite3
import Testing
@testable import NyaCompanion

struct ContextTests {
    private let a = UUID().uuidString.lowercased()
    private let b = UUID().uuidString.lowercased()
    private let base = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    private let sample = #"{"type":"event_msg","payload":{"type":"token_count","info":{"total_token_usage":{"total_tokens":1200000},"last_token_usage":{"total_tokens":150000},"model_context_window":200000}}}"#

    @Test func contextIsPerRequestAndCanDecrease() {
        var usage: ContextUsage?
        ContextUsage.consume(Data(sample.utf8), into: &usage)
        #expect(usage?.label == "75%")
        #expect(usage?.detail == "150,000 / 200,000 tokens")
        for bad in [#"{"type":"event_msg","payload":{"type":"token_count","info":null}}"#,
                    sample.replacingOccurrences(of: "200000", with: "0"),
                    sample.replacingOccurrences(of: "event_msg", with: "response_item")] {
            ContextUsage.consume(Data(bad.utf8), into: &usage)
            #expect(usage?.used == 150000)
        }
        ContextUsage.consume(Data(#"{"type":"compacted","payload":{}}"#.utf8), into: &usage)
        #expect(usage == nil)
        ContextUsage.consume(Data(sample.replacingOccurrences(of: "150000", with: "20000").utf8), into: &usage)
        #expect(usage?.label == "10%")
        #expect(ContextUsage(used: 2, capacity: 5000).label == "<1%")
        #expect(ContextUsage(used: 4999, capacity: 5000).label == "99%")
        #expect(ContextUsage(used: 5050, capacity: 5000).fraction == 1)
    }

    @Test func windowsExcludeWorkChatAndSettings() throws {
        defer { try? FileManager.default.removeItem(at: base) }
        let date = Date(timeIntervalSince1970: 1700000000)
        let folder = base.appendingPathComponent("2023/11/14")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appendingPathComponent("codex-desktop-fixture-78-t0-i1-221320-0.log")
        let tracker = WorkSessionLog(root: base, launched: date, pid: 78)
        func line(_ number: Int, _ route: String) -> String {
            "2023-11-14T22:13:21.000Z info [electron-message-handler] IAB_LIFECYCLE received browser sidebar owner sync browserTabId=null conversationId=client-new-thread:id originWebContentsId=1 ownerRoutePath=\(route) windowId=\(number)\n"
        }
        let start = line(1, "/local/" + a) + line(2, "/local/" + b + "?tab=1") + line(3, "/c/" + a)
        try Data(start.utf8).write(to: file)
        #expect(!tracker.isActive(at: date.addingTimeInterval(2)))
        #expect(tracker.localWindows == Set([a,b]))
        try Data((start + line(1, "/settings/account") + line(2, "/g/abc/c/" + b)).utf8).write(to: file)
        #expect(!tracker.isActive(at: date.addingTimeInterval(3)))
        #expect(tracker.localWindows == Set<String>())
    }

    @Test func ringGeometryAndHover() {
        for screen in [CGRect(x: 0, y: 38, width: 1440, height: 830),
                       CGRect(x: -1024, y: -70, width: 1024, height: 700)] {
            for point in [CGPoint(x: screen.minX - 24, y: screen.minY + 2),
                          CGPoint(x: screen.maxX - 110, y: screen.maxY - 148),
                          CGPoint(x: screen.midX, y: screen.midY)] {
                let pet = CGRect(origin: point, size: CGSize(width: 132, height: 143))
                for count in [1, 2, 5, 13, 30] {
                    let layout = RingLayout(count: count, pet: pet, screen: screen)
                    #expect(screen.contains(layout.frame))
                    #expect(!layout.frame.intersects(pet.insetBy(dx: 1, dy: 1)))
                    #expect(layout.circles.count == count)
                    #expect(layout.hit(point) == nil)
                    for (i, circle) in layout.circles.enumerated() {
                        let p = CGPoint(x: circle.midX + layout.frame.minX, y: circle.midY + layout.frame.minY)
                        #expect(layout.hit(p) == i)
                        let tip = layout.tooltip(index: i, size: CGSize(width: 302, height: 64), screen: screen)
                        #expect(screen.contains(tip))
                        #expect(!tip.contains(p))
                    }
                }
            }
        }
    }

    private func sql(_ name: String, _ query: String) throws {
        var db: OpaquePointer?
        defer { sqlite3_close(db) }
        let rc = sqlite3_open(base.appendingPathComponent(name).path, &db)
        try #require(rc == SQLITE_OK)
        let result = sqlite3_exec(db, query, nil, nil, nil)
        try #require(result == SQLITE_OK)
    }

    @Test func historicalForegroundAndConcurrentBackground() throws {
        defer { try? FileManager.default.removeItem(at: base) }
        let sessions = base.appendingPathComponent("sessions", isDirectory: true)
        try FileManager.default.createDirectory(at: sessions, withIntermediateDirectories: true)
        let old = sessions.appendingPathComponent("rollout-old-\(a).jsonl")
        let active = sessions.appendingPathComponent("rollout-new-\(b).jsonl")
        func header(_ id: String) -> String {
            "{\"type\":\"session_meta\",\"payload\":{\"id\":\"\(id)\",\"originator\":\"Codex Desktop\",\"source\":\"vscode\"}}\n"
        }
        func event(_ type: String) -> String {
            let clock = ISO8601DateFormatter()
            clock.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            return "{\"timestamp\":\"\(clock.string(from: Date()))\",\"type\":\"event_msg\",\"payload\":{\"type\":\"\(type)\",\"turn_id\":\"t\"}}\n"
        }
        try Data((header(a) + sample + "\n").utf8).write(to: old)
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSinceNow: -3600)], ofItemAtPath: old.path)
        let transcript = header(b) + event("task_started") + sample.replacingOccurrences(of: "150000", with: "20000") + "\n"
        try Data(transcript.utf8).write(to: active)
        try sql("state_5.sqlite", """
        CREATE TABLE threads(id TEXT, name TEXT, title TEXT, archived INTEGER, rollout_path TEXT);
        INSERT INTO threads VALUES ('\(a)','旧会话','提示词',0,'\(old.path)'),('\(b)','后台任务','提示词',0,'\(active.path)');
        """)
        try sql(".codex-global-state.sqlite", """
        CREATE TABLE settings(key TEXT,value TEXT);
        INSERT INTO settings VALUES ('desktop-last-route-v1','{"route":"/local/\(a)","row":{}}');
        """)
        let shown = DispatchSemaphore(value: 0)
        let completion = DispatchSemaphore(value: 0)
        let ended = DispatchSemaphore(value: 0)
        let cleared = DispatchSemaphore(value: 0)
        let monitor = RolloutMonitor(sessions: sessions, inbox: ApprovalInbox(directory: base), contexts: { rows in
            if rows.count == 2 && rows.contains(where: { $0.id == a && $0.title == "旧会话" && !$0.running && $0.usage?.label == "75%" })
                && rows.contains(where: { $0.id == b && $0.title == "后台任务" && $0.running && $0.usage?.label == "10%" }) {
                shown.signal()
            }
            if rows.count == 1 && rows.first?.id == a { ended.signal() }
            if rows.isEmpty { cleared.signal() }
        }, completed: { title in
            if title == "后台任务" { completion.signal() }
        }, output: { _ in })
        monitor.start(desktopLaunchedAt: Date(timeIntervalSinceNow: -60))
        defer { monitor.stop() }
        try #require(shown.wait(timeout: .now() + 4) == .success)
        let handle = try FileHandle(forWritingTo: active)
        try handle.seekToEnd()
        try handle.write(contentsOf: Data(event("task_complete").utf8))
        try handle.close()
        try #require(completion.wait(timeout: .now() + 5) == .success)
        try #require(ended.wait(timeout: .now() + 5) == .success)
        try sql(".codex-global-state.sqlite", "UPDATE settings SET value='{\"route\":\"/c/\(b)\"}';")
        try #require(cleared.wait(timeout: .now() + 4) == .success)
    }
}
