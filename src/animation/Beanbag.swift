import Foundation

/// All sofa cels are complete drawings. The last standing pose comes from
/// the hand-retouched petting atlas so it matches the usual idle character.
struct Beanbag {
    enum Frame: Int {
        case sitting, stretch, falling, resting, leftUp, rightUp
        case leaning, onSide, asleep
        case rubEyes, ribbon, laptop, leftLow, leftMid, rightLow, rightMid
        case standing

        // Each row has five complete drawings. The foot animation keeps its own clock.
        static let patRows: [Frame] = [.resting, .asleep, .leftLow, .leftMid, .leftUp,
                                       .rightLow, .rightMid, .rightUp]

        var patHead: PetPat.Head? {
            guard Self.patRows.contains(self) else { return nil }
            return self == .asleep ? .sleeping : .reclining
        }
    }

    private enum Phase {
        case awake, pending, settling(TimeInterval), lounging
        case turning(TimeInterval), sleeping(until: TimeInterval?), turningBack(TimeInterval)
        case gettingUp(TimeInterval, from: Frame?), standing(TimeInterval)
    }

    struct Swing {
        let start: TimeInterval
        let leftFirst: Bool
        let both: Bool

        static func schedule(after now: TimeInterval, first: Bool = false) -> Swing {
            Swing(start: now + Double.random(in: first ? 3...6 : 8...18), leftFirst: Bool.random(), both: Bool.random())
        }

        // Hold the high point and let the foot settle before the other moves.
        func frame(at now: TimeInterval) -> Frame? {
            let elapsed = now - start
            guard elapsed >= 0 else { return .resting }
            let second = elapsed >= 1.12
            if second && !both { return nil }
            let left = second ? !leftFirst : leftFirst
            let t = second ? elapsed - 1.12 : elapsed
            switch t {
            case ..<0.13: return left ? .leftLow : .rightLow
            case ..<0.26: return left ? .leftMid : .rightMid
            case ..<0.59: return left ? .leftUp : .rightUp
            case ..<0.74: return left ? .leftMid : .rightMid
            case ..<0.92: return left ? .leftLow : .rightLow
            default: return !second && both ? .resting : nil
            }
        }
    }

    private var phase = Phase.awake
    private var nextTurn: TimeInterval?
    private var lastFrame: Frame?
    private var receivedDisplay = false
    private var swing: Swing?
    private var firstSwing = true

    mutating func update(_ display: QuotaDisplay?, at now: TimeInterval) {
        guard let display else { self = Beanbag(); return }
        defer { receivedDisplay = true }
        if display.usage?.used == 100 {
            switch phase {
            case .awake, .gettingUp, .standing:
                nextTurn = nil
                firstSwing = true
                phase = receivedDisplay ? .pending : .lounging
            default: break
            }
        } else {
            // Expiry clears the old quota and ends the break. No new request
            // is needed for the pet to wake up. The dial can still be unknown.
            swing = nil
            switch phase {
            case .settling, .lounging, .turning, .sleeping, .turningBack:
                phase = .gettingUp(now, from: lastFrame)
            case .pending: phase = .awake
            default: break
            }
        }
    }

    mutating func frame(at now: TimeInterval, activity: Activity,
                        reduced: Bool, night: Bool = false, petting: Bool = false) -> Frame? {
        let result = nextFrame(at: now, activity: activity, reduced: reduced, night: night, petting: petting)
        lastFrame = result
        return result
    }

    private mutating func nextFrame(at now: TimeInterval, activity: Activity,
                                    reduced: Bool, night: Bool, petting: Bool) -> Frame? {
        if case .standing(let start) = phase {
            if activity == .idle && !reduced && now - start < 0.24 { return .standing }
            phase = .awake
            return nil
        }
        if case .gettingUp(let start, let source) = phase {
            guard !reduced, activity == .idle || activity == .running else {
                phase = .awake
                return nil
            }
            let elapsed = now - start
            let lead: TimeInterval
            switch source {
            case .asleep, .onSide:
                lead = 0.46
                if elapsed < 0.25 { return .onSide }
                if elapsed < lead { return .leaning }
            case .leaning:
                lead = 0.21
                if elapsed < lead { return .leaning }
            default:
                lead = 0.20
                if elapsed < lead { return .stretch }
            }
            let t = elapsed - lead
            if t < 0.70 { return .rubEyes }
            if activity == .running && t < 1.60 { return t < 1.18 ? .ribbon : .laptop }
            if t < 0.90 { return .sitting }
            guard t < 1.14 else {
                phase = .awake
                return nil
            }
            phase = .standing(start + lead + 0.90)
            return .standing
        }
        guard activity == .idle else {
            swing = nil
            nextTurn = nil
            switch phase {
            case .settling, .turning, .turningBack:
                phase = night ? .sleeping(until: nil) : .lounging
            default: break
            }
            return nil
        }
        if case .awake = phase { return nil }
        if reduced {
            swing = nil
            nextTurn = nil
            phase = night ? .sleeping(until: nil) : .lounging
            return night ? .asleep : .resting
        }
        if case .pending = phase { phase = .settling(now) }
        if case .settling(let start) = phase {
            let t = now - start
            if t < 0.18 { return .laptop }
            if t < 0.48 { return .ribbon }
            if t < 0.82 { return .sitting }
            if night {
                if t < 1.36 { return .leaning }
                if t < 1.82 { return .onSide }
            } else {
                if t < 1.63 { return .stretch }
                if t < 1.94 { return .falling }
            }
            phase = night ? .sleeping(until: nil) : .lounging
        }
        if case .lounging = phase, night {
            if petting { return .resting }
            swing = nil
            nextTurn = nil
            phase = lastFrame == nil ? .sleeping(until: nil) : .turning(now)
        }
        if case .turning(let start) = phase {
            if petting && lastFrame == .resting && now - start >= 1.25 {
                // Keep the next drawing after release at the start of the roll.
                phase = .turning(now - 1.25)
                return .resting
            }
            let t = now - start
            if t < 1.25 { return .resting }
            if t < 1.48 { return .leaning }
            if t < 1.82 { return .onSide }
            // Start the nap when the first sleeping frame is actually shown.
            phase = .sleeping(until: night ? nil : now + Double.random(in: 20...40))
        }
        if case .sleeping(let until) = phase {
            if night {
                // A daytime nap that runs into the night lasts until dawn.
                phase = .sleeping(until: nil)
                return .asleep
            }
            if petting { return .asleep }
            if let until, now < until { return .asleep }
            phase = .turningBack(now)
        }
        if case .turningBack(let start) = phase {
            let t = now - start
            if t < 0.32 { return .onSide }
            if t < 0.53 { return .leaning }
            if t < 1.18 { return .resting }
            phase = .lounging
        }
        guard case .lounging = phase else { return nil }
        if nextTurn == nil { nextTurn = now + Double.random(in: 30...60) }
        if let nextTurn, now >= nextTurn {
            if let swing, now >= swing.start, let pose = swing.frame(at: now) { return pose }
            if petting { return .resting }
            self.nextTurn = nil
            swing = nil
            phase = .turning(now)
            return .resting
        }
        if let frame = swing?.frame(at: now) { return frame }
        swing = .schedule(after: now, first: firstSwing)
        firstSwing = false
        return .resting
    }
}
