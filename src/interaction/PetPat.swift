import Foundation

/// Local coordinates have their origin at the top left of the sprite.
struct PetPat {
    enum Head {
        case upright, reclining, sleeping

        // These ellipses use the same top-left coordinates as the 192 × 208 artwork.
        func area(in bounds: CGRect) -> CGRect {
            let rect: CGRect
            switch self {
            case .upright:
                return CGRect(x: bounds.minX + bounds.width * 0.165,
                              y: bounds.minY + bounds.height * 0.145,
                              width: bounds.width * 0.67, height: bounds.height * 0.34)
            case .reclining: rect = CGRect(x: 43, y: 54, width: 108, height: 59)
            case .sleeping: rect = CGRect(x: 71, y: 77, width: 98, height: 66)
            }
            let sx = bounds.width / CGFloat(PetArt.width), sy = bounds.height / CGFloat(PetArt.height)
            return CGRect(x: bounds.minX + rect.minX * sx, y: bounds.minY + rect.minY * sy,
                          width: rect.width * sx, height: rect.height * sy)
        }
    }

    private var head: Head = .upright
    // Allow all four steps of a quick reversal before easing back to the centre.
    private var recenterAfter: TimeInterval { head == .upright ? 0.28 : 0.40 }
    private var releaseAfter: TimeInterval { head == .upright ? 0.70 : 0.80 }
    private struct Stroke {
        var extreme: CGPoint
        var direction: CGFloat = 0
        var lastTravel: TimeInterval
        var began: TimeInterval
    }
    private var stroke: Stroke?
    private var following = false
    private var lastX: CGFloat = 0
    private var lastMotion: TimeInterval = 0
    private var lastStep: TimeInterval = 0
    private var lean = 0
    private var began: TimeInterval = 0
    private var startLeft = true
    private var ends: TimeInterval = 0
    private(set) var holdingGaze = false

    func pettingSofa(at now: TimeInterval) -> Bool {
        head != .upright && (following ? now - lastMotion < releaseAfter : now < ends)
    }

    private func onHead(_ point: CGPoint, in area: CGRect) -> Bool {
        guard !area.isEmpty else { return false }
        let x = (point.x - area.midX) / (area.width / 2)
        let y = (point.y - area.midY) / (area.height / 2)
        return x * x + y * y <= 1
    }

    /// Follow a passing cursor normally. A return leg must cover 16 points
    /// inside the head before this becomes a pat. Briefly hold the last gaze
    /// as the pointer turns so the eyes don't flick back just before closing.
    private mutating func sample(_ point: CGPoint, at now: TimeInterval) {
        guard var leg = stroke, now - leg.lastTravel < 0.42 else {
            stroke = Stroke(extreme: point, lastTravel: now, began: now)
            return
        }
        let dx = point.x - leg.extreme.x
        let dy = point.y - leg.extreme.y
        if leg.direction == 0 {
            guard abs(dx) >= 16 else { return }
            guard abs(dx) > abs(dy) else { stroke = nil; return }
            leg.direction = dx.sign == .minus ? -1 : 1
        } else if dx * leg.direction < 0 {
            holdingGaze = abs(dx) >= 4 && now - leg.lastTravel < 0.14
            guard abs(dx) >= 16 else { return }
            guard abs(dx) > abs(dy) else { stroke = nil; holdingGaze = false; return }
            leg.direction *= -1
            if now - leg.began >= 0.09 && !following {
                following = true
                lastMotion = now
                lastStep = now
                lastX = point.x
                lean = 0
            }
        } else if dx == 0 {
            return
        }
        leg.extreme = point
        leg.lastTravel = now
        stroke = leg
    }

    /// Step through neighbouring cels so even a fast sweep crosses the centre.
    private mutating func follow(x: CGFloat?, center: CGFloat, at now: TimeInterval) -> Reaction? {
        if let x, abs(x - lastX) >= 2 {
            lastX = x
            lastMotion = now
        }
        let quiet = now - lastMotion
        if quiet >= releaseAfter {
            following = false
            stroke = nil
            return nil
        }
        if now - lastStep >= (head == .upright ? 0.052 : 0.085) {
            let distance = quiet < recenterAfter ? lastX - center : 0
            let extent = abs(distance)
            let target = (distance < 0 ? -1 : 1) * (extent > 19 ? 2 : extent > 6 ? 1 : 0)
            lean += (target - lean).signum()
            lastStep = now
        }
        return Reaction(frame: [2, 1, 0, 4, 5][lean + 2])
    }

    struct Reaction: Equatable {
        let frame: Int
    }

    mutating func update(mouse: CGPoint, bounds: CGRect, at now: TimeInterval, activity: Activity,
                         enabled: Bool, pressed: Bool, tap: CGPoint?, reduced: Bool,
                         head: Head? = .upright) -> Reaction? {
        guard enabled, let head, activity == .idle || (head == .upright && activity == .running) else {
            self = PetPat()
            return nil
        }
        if self.head != head {
            self = PetPat()
            self.head = head
        }
        holdingGaze = false
        let area = head.area(in: bounds)
        let touching = !pressed && onHead(mouse, in: area)
        if let tap, onHead(tap, in: area) {
            stroke = nil
            following = false
            startLeft = tap.x < area.midX
            began = now
            ends = now + (head == .reclining ? 1.32 : 1.1)
        } else if following {
            ends = 0
        } else if touching {
            sample(mouse, at: now)
        } else {
            stroke = nil
        }
        if following {
            guard let pose = follow(x: touching ? mouse.x : nil, center: area.midX, at: now) else { return nil }
            return reduced ? Reaction(frame: 0) : pose
        }
        guard now < ends else { return nil }
        if reduced { return Reaction(frame: 0) }
        let elapsed = now - began
        if head == .sleeping {
            // A sleeping pet nuzzles once, toward the tap, without lifting her cheek.
            switch elapsed {
            case ..<0.14: return Reaction(frame: 0)
            case ..<0.30: return Reaction(frame: startLeft ? 1 : 4)
            case ..<0.70: return Reaction(frame: startLeft ? 2 : 5)
            case ..<0.86: return Reaction(frame: startLeft ? 1 : 4)
            default: return Reaction(frame: 0)
            }
        }
        let t = head == .reclining ? elapsed / 1.2 : elapsed
        // One nuzzle in each direction. Hold each extreme longer than its inbetweens.
        let i: Int
        switch t {
        case ..<0.10: i = 0
        case ..<0.20: i = 1
        case ..<0.38: i = 2
        case ..<0.48: i = 1
        case ..<0.59: i = 3
        case ..<0.69: i = 4
        case ..<0.87: i = 5
        case ..<0.97: i = 4
        default: i = 0
        }
        return Reaction(frame: startLeft ? i : [0, 4, 5, 3, 1, 2][i])
    }
}
