import Foundation

struct Turn: Hashable, Codable {
    let sessionID: String
    let turnID: String
}

enum Activity: String {
    case idle, running, waiting, jumping, failed
}

enum Lifecycle: Equatable {
    case started
    case finished
    case failed
    case interrupted
}

enum Approval: String, Codable {
    case requested, resumed
}

struct ApprovalEvent: Codable {
    let turn: Turn
    let kind: Approval
    let timestamp: Date
}

struct RolloutEvent {
    let turn: Turn
    let kind: Lifecycle
    let timestamp: Date
    let observedLive: Bool
}

struct Presentation: Equatable {
    let activity: Activity
    let revision: UInt64
}

struct CodexState {
    private var active: [Turn: Date] = [:]
    private var approvals: [Turn: ApprovalEvent] = [:]
    private var workActive = false
    private var reaction: Activity?
    private var replayReaction = false
    private(set) var presentation = Presentation(activity: .idle, revision: 0)

    mutating func apply(_ event: RolloutEvent) {
        switch event.kind {
        case .started:
            active[event.turn] = event.timestamp
            reaction = nil
        case .finished, .failed, .interrupted:
            let wasActive = active.removeValue(forKey: event.turn) != nil
            approvals.removeValue(forKey: event.turn)
            guard wasActive, active.isEmpty, !workActive else { return }
            reaction = nil
            if event.observedLive {
                switch event.kind {
                case .finished: reaction = .jumping
                case .failed: reaction = .failed
                case .interrupted, .started: break
                }
                replayReaction = reaction != nil
            }
        }
    }

    mutating func setApprovals(_ events: [ApprovalEvent]) {
        approvals.removeAll(keepingCapacity: true)
        for event in events {
            guard let started = active[event.turn], event.timestamp >= started else { continue }
            if let previous = approvals[event.turn] {
                if previous.timestamp > event.timestamp { continue }
                if previous.timestamp == event.timestamp, previous.kind == .resumed { continue }
            }
            approvals[event.turn] = event
        }
    }

    mutating func removeTurns(_ turns: Set<Turn>) {
        for turn in turns {
            active.removeValue(forKey: turn)
            approvals.removeValue(forKey: turn)
        }
    }

    var activeTurns: Set<Turn> { Set(active.keys) }

    mutating func endReaction(revision: UInt64) {
        if presentation.revision == revision { reaction = nil }
    }

    mutating func setWorkActive(_ value: Bool) {
        workActive = value
        if value { reaction = nil }
    }

    mutating func reset() {
        workActive = false
        active.removeAll()
        approvals.removeAll()
        reaction = nil
        replayReaction = false
    }

    mutating func refresh() -> Presentation {
        let next: Activity
        if approvals.values.contains(where: { $0.kind == .requested }) {
            next = .waiting
        } else if workActive || !active.isEmpty {
            next = .running
        } else {
            next = reaction ?? .idle
        }
        let replay = next == reaction && replayReaction
        replayReaction = false
        guard next != presentation.activity || replay else { return presentation }
        presentation = Presentation(activity: next, revision: presentation.revision &+ 1)
        return presentation
    }
}
