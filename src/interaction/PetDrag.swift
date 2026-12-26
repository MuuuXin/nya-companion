import Foundation

struct PetDrag {
    enum Direction: String {
        case left = "running-left"
        case right = "running-right"
    }

    private static let threshold: CGFloat = 3
    private let anchor: CGPoint
    private let origin: CGPoint
    private var previous: CGPoint
    private var turningPoint: CGFloat
    private var direction: Direction = .right
    private var started: TimeInterval?
    private var lastMove: TimeInterval?
    var hasMoved: Bool { started != nil }

    init(mouse: CGPoint, origin: CGPoint) {
        anchor = mouse
        self.origin = origin
        previous = mouse
        turningPoint = mouse.x
    }

    // Use screen coordinates so moving the panel doesn't change the grab point.
    mutating func move(to mouse: CGPoint, at now: TimeInterval) -> CGPoint? {
        let dx = mouse.x - anchor.x
        let dy = mouse.y - anchor.y
        guard mouse != previous, started != nil || hypot(dx, dy) >= Self.threshold else { return nil }
        if running(at: now) == nil { started = now }

        // Measure reversals from the furthest point, even for slow one-point steps.
        if mouse.x - turningPoint >= Self.threshold { direction = .right }
        if turningPoint - mouse.x >= Self.threshold { direction = .left }
        turningPoint = direction == .right ? max(turningPoint, mouse.x) : min(turningPoint, mouse.x)
        previous = mouse
        lastMove = now
        return CGPoint(x: origin.x + dx, y: origin.y + dy)
    }

    func running(at now: TimeInterval) -> (direction: Direction, elapsed: TimeInterval)? {
        guard let started, let lastMove, now - lastMove < 0.18 else { return nil }
        return (direction, now - started)
    }
}
