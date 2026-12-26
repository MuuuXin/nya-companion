import Foundation
import Testing
@testable import NyaCompanion

struct WorkSessionTests {
    private let a = "local-chatgpt:" + UUID().uuidString
    private let b = UUID().uuidString
    private let base = Date(timeIntervalSince1970: 1_700_000_000)
    private let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)

    private func log(_ name: String = "main", pid: Int = 123) throws -> URL {
        let day = root.appendingPathComponent("2023/11/14")
        try FileManager.default.createDirectory(at: day, withIntermediateDirectories: true)
        return day.appendingPathComponent("codex-desktop-\(name)-\(pid)-t0-i1-221320-0.log")
    }

    private func event(_ verb: String, _ id: String, _ offset: Double) -> Data {
        let format = ISO8601DateFormatter()
        format.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let time = format.string(from: base.addingTimeInterval(offset))
        return Data(("\(time) info [browser-session-registry] IAB_LIFECYCLE \(verb) "
                     + "local Work session route conversationId=\(id) ownerWebContentsId=1 windowId=1\n").utf8)
    }

    @Test func multipleSessionsAndPartialLines() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let tracker = WorkSessionLog(root: root, launched: base, pid: 123)
        let file = try log()
        try event("prepared", a, -5).write(to: file)
        try event("prepared", b, 0).write(to: log(pid: 456))
        #expect(!tracker.isActive(at: base))
        let handle = try FileHandle(forWritingTo: file)
        defer { try? handle.close() }
        try handle.seekToEnd()
        let start = event("prepared", a, 0)
        try handle.write(contentsOf: start.dropLast())
        #expect(!tracker.isActive(at: base))
        try handle.write(contentsOf: Data([10]))
        #expect(tracker.isActive(at: base))
        try handle.write(contentsOf: event("prepared", b, 1) + event("canceled", a, 2))
        #expect(tracker.isActive(at: base.addingTimeInterval(2)))
        try handle.write(contentsOf: event("canceled", b, 3))
        #expect(!tracker.isActive(at: base.addingTimeInterval(3)))
        try handle.write(contentsOf: event("prepared", a, 4))
        #expect(tracker.isActive(at: base.addingTimeInterval(4)))
        #expect(!tracker.isActive(at: base.addingTimeInterval(7300)))
    }

    @Test func rotatedLogsAndRestart() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let file = try log()
        try event("prepared", a, 1).write(to: file)
        let tracker = WorkSessionLog(root: root, launched: base, pid: 123)
        #expect(tracker.isActive(at: base.addingTimeInterval(2)))
        try event("canceled", a, 3).write(to: log("next"))
        #expect(!tracker.isActive(at: base.addingTimeInterval(5)))
        let reloaded = WorkSessionLog(root: root, launched: base, pid: 123)
        #expect(!reloaded.isActive(at: base.addingTimeInterval(6)))
        try event("prepared", b, 7).write(to: file, options: .atomic)
        #expect(tracker.isActive(at: base.addingTimeInterval(8)))
    }

    @Test func workAndApprovalCoexist() {
        var state = CodexState()
        state.setWorkActive(true)
        #expect(state.refresh().activity == .running)
        let turn = Turn(sessionID: a, turnID: b)
        state.apply(RolloutEvent(turn: turn, kind: .started, timestamp: base, observedLive: true))
        state.setApprovals([ApprovalEvent(turn: turn, kind: .requested, timestamp: base)])
        #expect(state.refresh().activity == .waiting)
        state.apply(RolloutEvent(turn: turn, kind: .finished, timestamp: base, observedLive: true))
        #expect(state.refresh().activity == .running)
        state.setWorkActive(false)
        #expect(state.refresh().activity == .idle)
        state.setWorkActive(true)
        state.reset()
        #expect(state.refresh().activity == .idle)
    }
}
