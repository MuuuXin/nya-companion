import Foundation

struct PetGaze {
    private var previous: CGPoint?
    private var followFrom: TimeInterval = 0
    private var followUntil: TimeInterval = 0
    private var releaseUntil: TimeInterval = 0
    private var facing: Int?
    private var nextGlance: TimeInterval?
    private var firstSide = 0

    init(releasedAt: TimeInterval? = nil) {
        if let releasedAt { releaseUntil = releasedAt + 1.5 }
    }

    // Both points use AppKit screen coordinates (+y up). A nil pose keeps the idle animation.
    mutating func pose(mouse: CGPoint, eyes: CGPoint, at now: TimeInterval) -> Int? {
        let dx = mouse.x - eyes.x
        let dy = mouse.y - eyes.y
        let distance = hypot(dx, dy)
        let moved = previous.map { hypot(mouse.x - $0.x, mouse.y - $0.y) >= 2 } ?? false
        if previous == nil || moved { previous = mouse }

        let watchingRelease = now < releaseUntil
        if moved && distance <= 400 {
            if now >= followUntil && !watchingRelease && facing == nil { followFrom = now + 0.09 }
            followUntil = now + 1
        }
        if watchingRelease || (distance <= 400 && now < followUntil) {
            nextGlance = nil
            guard distance >= 14, now >= followFrom else {
                facing = nil
                return nil
            }
            let angle = atan2(dx, dy) * 8 / CGFloat.pi
            // Keep a small margin at direction boundaries to avoid flicker.
            if let facing {
                let delta = (angle - CGFloat(facing)).remainder(dividingBy: 16)
                if abs(delta) < 0.65 { return facing }
            }
            let index = (Int(angle.rounded()) + 16) % 16
            facing = index
            return index
        }

        facing = nil
        if nextGlance == nil {
            nextGlance = now + Double.random(in: 30...90)
            firstSide = Bool.random() ? 4 : 12
        }
        guard let nextGlance, now >= nextGlance else { return nil }
        switch now - nextGlance {
        case ..<0.55: return firstSide
        case ..<0.75: return nil
        case ..<1.35: return 16 - firstSide
        default:
            self.nextGlance = nil
            return nil
        }
    }
}
