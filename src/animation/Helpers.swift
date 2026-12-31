import Foundation

struct HelperUpdate {
    let active: Set<Turn>
    var reports: [Turn: Lifecycle] = [:]
}

/// Match the main pet's 100 ms running cels, independent of the display timer.
struct Helpers {
    enum Pose: Int { case left, right, success, failure, walking }
    static let strideFrames = 4
    static let motionRows = 3
    static let frameCount = 4 + motionRows * strideFrames
    static let stepTime = 0.10
    private static let doorstep = 5
    static let greetingDuration = 0.6
    private static let exitDuration = Double(doorstep) * stepTime
    private static let interval = 0.7
    private static let handoff = greetingDuration + exitDuration + 0.2
    private static let capacity = 3
    static let edge: CGFloat = 240
    static let size = CGSize(width: edge + DesktopFrames.petSize.width, height: DesktopFrames.petSize.height)

    struct Greeting: Equatable {
        let outcome: Pose
        let beat: Int
    }

    struct Drawing: Equatable {
        let pose: Pose
        let rect: CGRect
        let opacity: Double
        var extra = 0
        var step: Int?
        var greeting: Greeting?

        // Reverse only grounded footfalls. The head and paper always face left.
        func frame(onRight: Bool) -> Int {
            guard let step else { return pose.rawValue }
            let row = pose == .walking ? 0 : (pose == .success ? 1 : 2)
            let column = onRight ? (strideFrames - step) % strideFrames : step
            return 4 + row * strideFrames + column
        }
    }

    private struct Worker {
        let turn: Turn
        let arrived: Double
        let slot: Int
        var result: Pose?
        var meet: Double?

        var freeAt: Double { meet.map { $0 + handoff } ?? (arrived + interval) }
        func finished(_ now: Double) -> Bool {
            guard let meet else { return false }
            return now >= meet + greetingDuration + exitDuration
        }
    }
    private var workers: [Worker] = []

    private var waiting: [Turn] = []

    private mutating func seatWorkers(at now: Double) {
        guard !waiting.isEmpty else { return }
        var free = max(now, workers.map(\.freeAt).max() ?? now)
        for slot in 0..<Self.capacity where !workers.contains(where: { $0.slot == slot }) {
            guard !waiting.isEmpty else { return }
            let worker = Worker(turn: waiting.removeFirst(), arrived: free, slot: slot)
            workers.append(worker)
            free = worker.freeAt
        }
    }

    mutating func update(_ update: HelperUpdate, at now: Double) {
        workers.removeAll {
            $0.finished(now) || ($0.meet == nil && !update.active.contains($0.turn) && update.reports[$0.turn] == nil)
        }
        let known = Set(workers.map(\.turn)).union(waiting)
        waiting.removeAll { !update.active.contains($0) }
        waiting += update.active.union(update.reports.keys).subtracting(known)
            .sorted(by: { $0.sessionID < $1.sessionID })
        seatWorkers(at: now)
        waiting.removeAll { !update.active.contains($0) }
        var free = workers.map(\.freeAt).max() ?? now
        for i in workers.indices {
            guard workers[i].meet == nil, let result = update.reports[workers[i].turn] else { continue }
            workers[i].result = result == .finished ? .success : .failure
            // Even an instant result completes its outward walk and pauses at the keyboard.
            let walk = Double(Self.steps(workers[i].slot)) * Self.stepTime
            let returning = walk - Self.exitDuration
            workers[i].meet = max(max(now, workers[i].arrived + walk) + 0.5 + returning, free)
            free = workers[i].freeAt
        }
    }

    private static func steps(_ slot: Int) -> Int { 7 + 6 * slot }

    // Snap both position and paws to the same cel, including on the return trip.
    private static func ticks(_ seconds: Double) -> Int {
        Int(max(0, seconds) / stepTime + 0.000001)
    }

    mutating func drawings(at now: Double, reduced: Bool) -> [Drawing] {
        workers.removeAll { $0.finished(now) }
        seatWorkers(at: now)
        var result: [Drawing] = []
        for worker in workers where reduced || now >= worker.arrived {
            let index = worker.slot
            let station = Self.steps(index)
            let outward = Self.ticks(now - worker.arrived)
            let beat = Int((now + Double(index) * 0.11) / 0.16)
            let working: Pose = reduced || beat.isMultiple(of: 2) ? .left : .right
            var pose = worker.result ?? working
            var position = station
            var greeting: Greeting?
            if !reduced {
                if outward < station {
                    position = outward
                    pose = .walking
                } else if let meet = worker.meet {
                    let age = now - meet
                    if age < 0 {
                        position = min(station, Self.doorstep + Self.ticks(-age))
                    } else if age < Self.greetingDuration {
                        position = Self.doorstep
                        greeting = Greeting(outcome: pose, beat: min(2, Self.ticks(age) / 2))
                    } else {
                        position = max(0, Self.doorstep - 1 - Self.ticks(age - Self.greetingDuration))
                    }
                }
            }
            let walking = position < station && greeting == nil
            let step = walking ? position % Self.strideFrames : nil
            // Only take the back row when passing another desk.
            let passing = walking && workers.contains {
                $0.slot < index && $0.arrived <= now && ($0.meet ?? .infinity) > now
            }
            let depth = passing ? CGFloat(max(0, min(4, position - Self.doorstep, station - position))) / 4 : 0
            let scale = 1 - depth * 0.13
            let size = DesktopFrames.helperSize.applying(CGAffineTransform(scaleX: scale, y: scale))
            let x = Self.edge + 34 - CGFloat(position * 12)
            let rect = CGRect(origin: CGPoint(x: x - size.width / 2, y: 47 * depth), size: size)
            result.append(Drawing(pose: pose, rect: rect, opacity: position == 0 ? 0 : 1,
                                  step: step, greeting: greeting))
        }
        if result.count == Self.capacity { result[1].extra = waiting.count }
        return result.sorted { $0.rect.minY > $1.rect.minY }
    }

    static func layout(pet: CGRect, screen: CGRect) -> (frame: CGRect, onRight: Bool) {
        let right = pet.minX - screen.minX < edge && screen.maxX - pet.maxX > pet.minX - screen.minX
        let x = right ? pet.minX : pet.minX - edge
        return (CGRect(origin: CGPoint(x: x, y: max(screen.minY, pet.minY)), size: size), right)
    }
}
