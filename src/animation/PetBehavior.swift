import AppKit

struct PetBehavior {
    static let overlayBehavior: NSWindow.CollectionBehavior = [
        .canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle
    ]

    static func isNight(hour: Int) -> Bool { hour >= 22 || hour < 7 }

    private var lastAwake: TimeInterval?
    private var previousMouse: CGPoint?

    mutating func resting(at now: TimeInterval, idleAtNight: Bool, mouse: CGPoint, pet: CGRect) -> Bool {
        defer { previousMouse = mouse }
        if !idleAtNight || lastAwake == nil ||
            (previousMouse != mouse && pet.insetBy(dx: -70, dy: -70).contains(mouse)) {
            lastAwake = now
        }
        return now - (lastAwake ?? now) >= 30
    }

    static func waveTime(waiting: Bool, elapsed: TimeInterval, reduceMotion: Bool) -> TimeInterval? {
        guard waiting, !reduceMotion, elapsed >= 15 else { return nil }
        return elapsed - 15
    }
}

// Position and deformation have separate lifetimes. The centre is motionless
// throughout the strongest compression and the small counter-rebound.
struct RingMotion {
    static let expandDuration: TimeInterval = 0.225
    static let collapseDuration: TimeInterval = 0.165
    private static let carryDuration: TimeInterval = 0.0345

    private(set) var value: CGFloat = 0
    private(set) var strain: CGFloat = 0
    private(set) var velocity: CGFloat = 0
    private var origin: CGFloat = 0
    private var residual: CGFloat = 0
    private var carry: CGFloat = 0
    private(set) var target: CGFloat = 0
    private var start: TimeInterval = 0
    private(set) var duration: TimeInterval = 0
    private(set) var moving = false

    mutating func aim(expanded: Bool, at now: TimeInterval, reduced: Bool) {
        advance(to: now)
        target = expanded ? 1 : 0
        if reduced {
            value = target
            strain = 0
            velocity = 0
            moving = false
            return
        }
        start = now
        origin = value
        residual = strain
        carry = velocity
        duration = (expanded ? Self.expandDuration : Self.collapseDuration) * max(0.55, sqrt(abs(target - origin)))
        moving = origin != target || residual != 0 || carry != 0
    }

    mutating func advance(to now: TimeInterval) {
        guard moving else { return }
        let seconds = max(0, now - start)
        let t = min(1, max(0, seconds / duration))
        if t >= 1 {
            value = target
            strain = 0
            velocity = 0
            moving = false
            return
        }
        func ease(_ x: CGFloat) -> CGFloat { x * x * (3 - 2 * x) }
        let travel = 0.46 * duration
        let u = min(1, seconds / travel)
        let brake = max(0, 1 - seconds / Self.carryDuration)
        value = origin + (target - origin) * ease(u) + carry * seconds * brake * brake * brake
        velocity = (target - origin) * 6 * u * (1 - u) / travel + carry * brake * brake * (4 * brake - 3)
        let weight = sqrt(abs(target - origin)) * (target == 1 ? 1 : 0.82)
        if u < 1 {
            // Bias the speed envelope toward acceleration. Peak at u = 1/3,
            // then relax before impact. Ease both ends to avoid a first-frame snap.
            let pulse = 6.75 * u * (1 - u) * (1 - u)
            let initial = u < 1.0 / 3 ? residual : 0
            strain = initial + (0.115 * weight - initial) * ease(pulse)
            return
        }
        // With the centre parked, compress, rebound once, and settle.
        let keys: [(Double, CGFloat)] = [(0.46, 0), (0.63, -0.115 * weight),
                                        (0.835, 0.024 * weight), (1, 0)]
        for (a,b) in zip(keys, keys.dropFirst()) where t <= b.0 {
            strain = a.1 + (b.1 - a.1) * ease((t - a.0) / (b.0 - a.0))
            break
        }
    }

    func deform(_ base: CGRect, horizontal: Bool, strength: CGFloat = 1) -> CGRect {
        let along = 1 + strength * strain
        let across = 1 - strength * strain * 0.70
        let w = base.width * (horizontal ? along : across)
        let h = base.height * (horizontal ? across : along)
        return CGRect(x: base.midX - w/2, y: base.midY - h/2, width: w, height: h)
    }

    func frame(from a: CGRect, to b: CGRect) -> CGRect {
        let size = a.width + (b.width - a.width) * value
        let x = a.midX + (b.midX - a.midX) * value
        let y = a.midY + (b.midY - a.midY) * value
        let base = CGRect(x: x - size/2, y: y - size/2, width: size, height: size)
        // Compress along the dominant travel axis, even for edge-clamped rows.
        return deform(base, horizontal: abs(b.midX - a.midX) > abs(b.midY - a.midY))
    }
}

struct PetNotice {
    private var waitingSince: TimeInterval?
    private var completion: (text: String, until: TimeInterval, count: Int)?

    mutating func waiting(_ value: Bool, at now: TimeInterval) {
        waitingSince = value ? (waitingSince ?? now) : nil
    }

    mutating func completed(_ title: String?, at now: TimeInterval) {
        let count = completion.map { now < $0.until ? $0.count + 1 : 1 } ?? 1
        let text = count > 1 ? "已完成 \(count) 项任务" : (title.map { "已完成 · " + $0 } ?? "任务已完成")
        completion = (text, now + 3, count)
    }

    mutating func message(at now: TimeInterval) -> String? {
        if let completion, now >= completion.until { self.completion = nil }
        if let waitingSince, now - waitingSince >= 0.6 { return "等待审批" }
        return completion?.text
    }
}
