import Foundation
import Testing
@testable import NyaCompanion

struct HelperTests {
    @Test func helpersTypeReportAndLeave() throws {
        let frames = try TestResources.builtIn.loadHelpers()
        #expect(frames.count == Helpers.frameCount)
        let turn = Turn(sessionID: "worker", turnID: "1")
        var team = Helpers()
        team.update(HelperUpdate(active: [turn]), at: 0)
        #expect(team.drawings(at: 0, reduced: false).first?.opacity == 0)
        #expect(team.drawings(at: 0.9, reduced: true).first?.pose == .left)
        #expect(team.drawings(at: 1.7, reduced: false).first?.pose == .left)
        #expect(team.drawings(at: 1.9, reduced: false).first?.pose == .right)
        team.update(HelperUpdate(active: [], reports: [turn: .finished]), at: 2)
        #expect(team.drawings(at: 2.2, reduced: false).first?.pose == .success)
        #expect(team.drawings(at: 5.6, reduced: false).isEmpty)
        team.update(HelperUpdate(active: [turn]), at: 6)
        team.update(HelperUpdate(active: []), at: 7)
        #expect(team.drawings(at: 7, reduced: false).isEmpty)
    }

    @Test func returningReversesStepsWithoutTurningOrJumping() throws {
        var team = Helpers()
        let turn = Turn(sessionID: "worker", turnID: "roundtrip")
        team.update(HelperUpdate(active: [turn]), at: 0)
        let outward = try (0..<7).map { i in
            let start = Double(i) * 0.1
            let drawing = try #require(team.drawings(at: start + 0.001, reduced: false).first)
            #expect(team.drawings(at: start + 0.099, reduced: false).first == drawing)
            return drawing
        }
        #expect(outward.allSatisfy { $0.pose == .walking && $0.rect.minY == 0 })
        #expect(Set(outward.map { $0.frame(onRight: false) }) == Set(4..<8))
        #expect(Set(outward.map { $0.frame(onRight: true) }) == Set(4..<8))
        team.update(HelperUpdate(active: [], reports: [turn: .failed]), at: 2)
        // Walk up to the laptop, pause for the reaction, then disappear behind it.
        let times = [2.55, 2.65, 3.35, 3.45, 3.55, 3.65, 3.75]
        for (time, prior) in zip(times, outward.reversed()) {
            let returning = try #require(team.drawings(at: time, reduced: false).first)
            #expect(returning.pose == .failure)
            #expect(returning.rect == prior.rect)
            #expect(returning.step == prior.step)
            #expect((12..<16).contains(returning.frame(onRight: false)))
        }
        #expect(team.drawings(at: 3.81, reduced: false).isEmpty)
        #expect(Helpers.preview(at: 0.15, reduced: true).first?.step == nil)
    }

    @Test func crowdAndScreenEdges() {
        let turns = Set((0..<5).map { Turn(sessionID: "helper-\($0)", turnID: "test") })
        var team = Helpers()
        team.update(HelperUpdate(active: turns), at: 0)
        let crowd = team.drawings(at: 5, reduced: false)
        #expect(crowd.count == 3)
        #expect(crowd.map(\.extra).reduce(0, +) == 2)
        let screen = CGRect(x: -1200, y: 0, width: 1200, height: 800)
        for x in [-1200.0, -140.0] {
            let layout = Helpers.layout(pet: CGRect(x: x, y: 20, width: 132, height: 143), screen: screen)
            #expect(layout.onRight == (x == -1200))
            #expect(screen.contains(layout.frame))
        }
    }

    @Test func fourStepWalkAndBothReactions() throws {
        let poses = try TestResources.builtIn.load().poses
        #expect(poses.puzzled.count == 4)
        var frames = Set<Int>()
        for tick in 0...Int(Helpers.previewDuration * 30) {
            let t = Double(tick) / 30
            let items = Helpers.preview(at: t, reduced: false)
            #expect(items.compactMap(\.greeting).count <= 1)
            for item in items {
                frames.insert(item.frame(onRight: false))
            }
            #expect(Helpers.preview(at: t, reduced: true).allSatisfy {
                $0.step == nil && $0.greeting == nil && $0.rect.minY == 0
            })
        }
        #expect(frames == Set(0..<16))
        for right in [true, false] {
            let success = try #require(HelperArt.response(.init(outcome: .success, beat: 1), onRight: right))
            #expect(success.nod > 3)
            #expect(success.image(in: poses) === poses.work[0])
            let failure = try #require(HelperArt.response(.init(outcome: .failure, beat: 1), onRight: right))
            #expect(failure.nod == 0)
            #expect(failure.lean == (right ? .right : .left))
        }
    }

    @Test func concurrentShortTurnsReportOneAtATime() {
        var team = Helpers()
        let turns = (0..<3).map { Turn(sessionID: "job-\($0)", turnID: "1") }
        team.update(HelperUpdate(active: Set(turns)), at: 0)
        let results = Dictionary(uniqueKeysWithValues: turns.map { ($0, Lifecycle.finished) })
        team.update(HelperUpdate(active: [], reports: results), at: 0.1)
        var greeted = 0
        var wasGreeting = false
        for tick in 0...390 {
            let items = team.drawings(at: Double(tick) / 30, reduced: false)
            let events = items.compactMap(\.greeting)
            #expect(events.count <= 1)
            if !events.isEmpty {
                if !wasGreeting { greeted += 1 }
                wasGreeting = true
            } else { wasGreeting = false }
        }
        #expect(greeted == turns.count)
        #expect(team.drawings(at: 14, reduced: false).isEmpty)
    }

    @Test func previewStaysInsideWindowAndShowsBothOutcomes() {
        var results = Set<Helpers.Pose>()
        for t in 0...Int(Helpers.previewDuration * 30) {
            for sprite in Helpers.preview(at: Double(t) / 30, reduced: false) {
                #expect(CGRect(origin: .zero, size: Helpers.size).contains(sprite.rect))
                results.insert(sprite.pose)
            }
        }
        #expect(results == [.left, .right, .success, .failure, .walking])
        #expect(Helpers.preview(at: Helpers.previewDuration + 0.1, reduced: true).isEmpty)
    }

    @Test func monitorSeparatesWorkersFromParentHistoryAndAutomaticReviews() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let format = ISO8601DateFormatter()
        format.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        func event(_ type: String, id: String = "job", error: Bool = false) -> String {
            let failure = error ? ",\"error\":{}" : ""
            return "{\"type\":\"event_msg\",\"timestamp\":\"\(format.string(from: Date()))\","
                + "\"payload\":{\"type\":\"\(type)\",\"turn_id\":\"\(id)\"\(failure)}}\n"
        }
        let worker = dir.appendingPathComponent("rollout-worker.jsonl")
        let header = #"{"type":"session_meta","payload":{"originator":"Codex Desktop","id":"worker","source":{"subagent":{"thread_spawn":{"depth":1}}},"subagent_history_start_ordinal":3}}"#
        let guardian = #"{"type":"session_meta","payload":{"originator":"Codex Desktop","id":"review","source":{"subagent":{"other":"guardian"}}}}"#
        try Data((guardian + "\n" + event("task_started")).utf8).write(to: dir.appendingPathComponent("rollout-review.jsonl"))
        let copied = event("task_started", id: "parent") + event("task_complete", id: "parent")
        try Data((header + "\n" + copied + event("task_started")).utf8).write(to: worker)
        let ready = DispatchSemaphore(value: 0), done = DispatchSemaphore(value: 0)
        var updates: [HelperUpdate] = []
        var mainEvents = 0
        let monitor = RolloutMonitor(sessions: dir, inbox: ApprovalInbox(directory: dir), helpers: {
            updates.append($0)
            ($0.active.isEmpty ? done : ready).signal()
        }, completed: { _ in mainEvents += 1 }, output: { _ in mainEvents += 1 })
        monitor.start(desktopLaunchedAt: Date().addingTimeInterval(-60))
        defer { monitor.stop() }
        try #require(ready.wait(timeout: .now() + 2) == .success)
        let file = try FileHandle(forWritingTo: worker)
        try file.seekToEnd()
        try file.write(contentsOf: Data(event("task_complete", error: true).utf8))
        try file.close()
        try #require(done.wait(timeout: .now() + 2) == .success)
        let job = Turn(sessionID: "worker", turnID: "job")
        #expect(updates.count == 2)
        #expect(updates.first?.active == [job])
        #expect(updates.first?.reports.isEmpty == true)
        #expect(updates.last?.reports == [job: .failed])
        #expect(mainEvents == 0)
    }
}

private extension Helpers {
    static let previewDuration = 8.2
    static func preview(at time: Double, reduced: Bool) -> [Drawing] {
        var demo = Helpers()
        let turns = (0..<3).map { Turn(sessionID: "preview-\($0)", turnID: "1") }
        for i in turns.indices {
            let start = Double(i) * 0.7
            if time < start { break }
            demo.update(HelperUpdate(active: Set(turns[...i])), at: start)
        }
        for i in turns.indices {
            let end = 3.6 + Double(i) * 0.7
            if time < end { break }
            demo.update(HelperUpdate(active: Set(turns.dropFirst(i + 1)), reports: [turns[i]: i == 1 ? .failed : .finished]), at: end)
        }
        return demo.drawings(at: time, reduced: reduced)
    }
}
