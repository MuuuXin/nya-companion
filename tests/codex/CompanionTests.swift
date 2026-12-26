import Foundation
import Testing
@testable import NyaCompanion

struct CompanionTests {
    private let a = Turn(sessionID: "first", turnID: "one")
    private let b = Turn(sessionID: "second", turnID: "two")
    private let t = Date(timeIntervalSince1970: 1_700_000_000)

    private func transition(_ turn: Turn, _ kind: Lifecycle, live: Bool = true) -> RolloutEvent {
        RolloutEvent(turn: turn, kind: kind, timestamp: t, observedLive: live)
    }

    @Test
    func testApprovalPriorityAndResumeAcrossTurns() {
        var state = CodexState()
        state.apply(transition(a, .started))
        state.apply(transition(b, .started))
        #expect(state.refresh().activity == .running)

        let waiting = ApprovalEvent(turn: a, kind: .requested, timestamp: t.addingTimeInterval(1))
        state.setApprovals([waiting])
        #expect(state.refresh().activity == .waiting)
        state.apply(transition(b, .finished))
        state.setApprovals([waiting])
        #expect(state.refresh().activity == .waiting)

        let resumed = ApprovalEvent(turn: a, kind: .resumed, timestamp: t.addingTimeInterval(2))
        state.setApprovals([resumed, waiting])
        #expect(state.refresh().activity == .running)
        state.apply(transition(a, .finished))
        let reaction = state.refresh()
        #expect(reaction.activity == .jumping)
        #expect(state.refresh() == reaction)
        state.endReaction(revision: reaction.revision)
        #expect(state.refresh().activity == .idle)
    }

    @Test
    func testHistoricalCompletionAndInterruptionDoNotPlaySuccess() {
        var state = CodexState()
        state.apply(transition(a, .started, live: false))
        state.apply(transition(a, .finished, live: false))
        #expect(state.refresh().activity == .idle)
        state.apply(transition(a, .started))
        state.apply(transition(a, .interrupted))
        #expect(state.refresh().activity == .idle)
        state.apply(transition(a, .started))
        state.apply(transition(a, .failed))
        #expect(state.refresh().activity == .failed)
        state.reset()
        #expect(state.refresh().activity == .idle)
    }

    @Test
    func testApprovalHelperEmitsOnlyStateAndIgnoresMissingRequests() throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let inbox = ApprovalInbox(directory: directory)
        try inbox.receive(hook("PreModelRequest", turn: a), at: t)
        #expect(inbox.events(for: [a]).isEmpty)
        try inbox.receive(hook("PermissionRequest", turn: a), at: t)
        try inbox.receive(hook("PreModelRequest", turn: a), at: t.addingTimeInterval(1))
        try inbox.receive(hook("PermissionRequest", turn: Turn(sessionID: "../foreign", turnID: "one")), at: t)
        let events = inbox.events(for: [a, b])
        #expect(events.map(\.kind) == [.requested, .resumed])
        let files = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
        #expect(files.count == 2)
        for file in files {
            let content = try String(contentsOf: file, encoding: .utf8)
            #expect(!(content.contains("sensitive marker")))
        }
    }

    @Test
    func testHooksInstallIdempotentlyAndRemoveOnlyOwnedEntries() throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let config = directory.appendingPathComponent("hooks.json")
        let other = #"{"description":"keep","hooks":{"Stop":[{"hooks":[{"type":"command","command":"stop helper"}]}],"PermissionRequest":[{"matcher":"X","hooks":[{"type":"command","command":"other helper"}]}]}}"#
        try Data(other.utf8).write(to: config)
        let tool = "/Path With Space/Nya's/NyaCompanion"
        #expect(try HookConfiguration.update(home: directory, executable: tool, install: true))
        let installed = try Data(contentsOf: config)
        #expect(!(try HookConfiguration.update(home: directory, executable: tool, install: true)))
        #expect((try Data(contentsOf: config)) == installed)
        #expect(try HookConfiguration.update(home: directory, executable: tool, install: false))
        let remaining = try JSONSerialization.jsonObject(with: Data(contentsOf: config)) as? NSDictionary
        let original = try JSONSerialization.jsonObject(with: Data(other.utf8)) as? NSDictionary
        #expect(remaining == original)
    }

    @Test
    func testAnimationContinuesAndInvalidReplacementPreservesFrames() throws {
        let assets = TestResources.builtIn
        let timing = assets.timing
        let atlas = assets.atlas
        let art = try PetArt.load(atlas: atlas, timing: timing)
        #expect(art.lookFrames.count == 16)
        #expect(art.animations.values.reduce(0) { $0 + $1.frames.count } == 57)
        for sample in stride(from: 0.0, through: 31, by: 0.1) {
            #expect(art[.running].timing.frame(at: sample) != nil)
        }
        #expect(art[.jumping].timing.frame(at: 1) == nil)

        var slot = PetArtSlot(art)
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let invalid = directory.appendingPathComponent("invalid.png")
        try Data("corrupt".utf8).write(to: invalid)
        #expect(throws: (any Error).self) { try slot.reload(atlas: invalid, timing: timing) }
        #expect(slot.art[.running].frames[0] === art[.running].frames[0])
        let wrongSize = assets.sofa
        #expect(FileManager.default.fileExists(atPath: wrongSize.path))
        #expect(throws: (any Error).self) { try slot.reload(atlas: wrongSize, timing: timing) }
        #expect(slot.art[.running].frames[0] === art[.running].frames[0])
        try slot.reload(atlas: TestResources.standard, timing: timing)
        #expect(slot.art.lookFrames.isEmpty)
        #expect(!(slot.art[.running].frames[0] === art[.running].frames[0]))
    }

    @Test
    func testLineReaderHandlesPartialAndOversizedWrites() {
        var reader = RolloutLines()
        var parsed = [String]()
        let record: (Data) -> Void = { parsed.append(String(decoding: $0, as: UTF8.self)) }
        reader.append(Data("part".utf8), consume: record)
        reader.append(Data("ial\nnext\n".utf8), consume: record)
        reader.append(Data(repeating: 65, count: RolloutLines.maxSize + 1), consume: record)
        reader.append(Data("\nafter\n".utf8), consume: record)
        #expect(parsed == ["partial", "next", "after"])
    }

    @Test
    func testMonitorTailsSessionAndReconcilesApprovalWithinOneSecond() throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let sessions = directory.appendingPathComponent("sessions", isDirectory: true)
        try FileManager.default.createDirectory(at: sessions, withIntermediateDirectories: true)
        let inbox = ApprovalInbox(directory: directory.appendingPathComponent("inbox", isDirectory: true))
        let transcript = sessions.appendingPathComponent("rollout-fixture.jsonl")
        let mainHeader = #"{"type":"session_meta","payload":{"id":"first","originator":"Codex Desktop","source":"vscode"}}"#
        let startedAt = Date().addingTimeInterval(-1)
        let preexisting = mainHeader + "\n" + rollout("task_started", at: startedAt)
        try Data(preexisting.utf8).write(to: transcript)

        let initial = DispatchSemaphore(value: 0)
        let pending = DispatchSemaphore(value: 0)
        let resumed = DispatchSemaphore(value: 0)
        let finished = DispatchSemaphore(value: 0)
        var runningEvents = 0
        let monitor = RolloutMonitor(sessions: sessions, inbox: inbox) { presentation in
            switch presentation.activity {
            case .running:
                runningEvents += 1
                (runningEvents == 1 ? initial : resumed).signal()
            case .waiting: pending.signal()
            case .jumping: finished.signal()
            default: break
            }
        }
        monitor.start(desktopLaunchedAt: Date().addingTimeInterval(-60))
        defer { monitor.stop() }
        try #require(initial.wait(timeout: .now() + 1) == .success)
        try inbox.receive(hook("PermissionRequest", turn: a))
        try #require(pending.wait(timeout: .now() + 1) == .success)
        try inbox.receive(hook("PreModelRequest", turn: a))
        try #require(resumed.wait(timeout: .now() + 1) == .success)
        let handle = try FileHandle(forWritingTo: transcript)
        defer { try? handle.close() }
        try handle.seekToEnd()
        try handle.write(contentsOf: Data(rollout("task_complete", at: Date()).utf8))
        try handle.synchronize()
        try #require(finished.wait(timeout: .now() + 1) == .success)
    }

    private func rollout(_ type: String, at date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return "{\"type\":\"event_msg\",\"timestamp\":\"\(formatter.string(from: date))\","
            + "\"payload\":{\"type\":\"\(type)\",\"turn_id\":\"one\"}}\n"
    }

    private func hook(_ event: String, turn: Turn) -> Data {
        Data("""
            {"hook_event_name":"\(event)","session_id":"\(turn.sessionID)","turn_id":"\(turn.turnID)",
            "tool_input":{"command":"sensitive marker"}}
            """.utf8)
    }

    private func temporaryDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }
}
