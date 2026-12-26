import AppKit
import Testing
@testable import NyaCompanion

struct PetBehaviorTests {
    @Test func localNightAndWake() {
        #expect(!PetBehavior.isNight(hour: 21))
        #expect(PetBehavior.isNight(hour: 22))
        #expect(PetBehavior.isNight(hour: 6))
        #expect(!PetBehavior.isNight(hour: 7))
        let rect = CGRect(x: 500, y: 300, width: 132, height: 143)
        var behavior = PetBehavior()
        #expect(behavior.resting(at: 10, idleAtNight: true, mouse: .zero, pet: rect) == false)
        #expect(behavior.resting(at: 39, idleAtNight: true, mouse: .zero, pet: rect) == false)
        #expect(behavior.resting(at: 40, idleAtNight: true, mouse: CGPoint(x: 30, y: 50), pet: rect) == true)
        #expect(behavior.resting(at: 41, idleAtNight: true, mouse: rect.origin, pet: rect) == false)
        #expect(behavior.resting(at: 72, idleAtNight: true, mouse: rect.origin, pet: rect) == true)
        #expect(behavior.resting(at: 73, idleAtNight: false, mouse: rect.origin, pet: rect) == false)
    }

    @Test func approvalTakesPriorityAndShortRequestsStayQuiet() {
        var notice = PetNotice()
        notice.waiting(true, at: 1)
        #expect(notice.message(at: 1.4) == nil)
        notice.waiting(false, at: 1.5)
        #expect(notice.message(at: 3) == nil)
        notice.waiting(true, at: 4)
        notice.completed("演示", at: 5)
        #expect(notice.message(at: 6) == "等待审批")
        notice.waiting(false, at: 7)
        #expect(notice.message(at: 7) == "已完成 · 演示")
        #expect(notice.message(at: 8) == nil)
        #expect(PetBehavior.waveTime(waiting: true, elapsed: 14, reduceMotion: false) == nil)
        #expect(PetBehavior.waveTime(waiting: true, elapsed: 15, reduceMotion: false) == 0)
        #expect(PetBehavior.waveTime(waiting: true, elapsed: 15, reduceMotion: true) == nil)
    }

    @Test func completionBurstUsesOneShortNotice() {
        var notice = PetNotice()
        notice.completed(nil, at: 0)
        #expect(notice.message(at: 0) == "任务已完成")
        notice.completed("任务二", at: 1)
        #expect(notice.message(at: 3.9) == "已完成 2 项任务")
        #expect(notice.message(at: 4) == nil)
        notice.completed("任务三", at: 5)
        #expect(notice.message(at: 5) == "已完成 · 任务三")
    }

    @Test func proximityUsesSmallSpatialMargin() {
        let screen = CGRect(x: 0, y: 0, width: 1200, height: 800)
        let pet = CGRect(x: 400, y: 200, width: 132, height: 143)
        let small = RingLayout(count: 1, pet: pet, screen: screen, compact: true)
        let full = RingLayout(count: 1, pet: pet, screen: screen)
        let near = CGPoint(x: small.frame.maxX + 3, y: small.frame.midY)
        #expect(small.isNear(near, active: false))
        #expect(full.isNear(near, active: true))
        let edge = CGPoint(x: full.frame.maxX + 5, y: full.frame.midY)
        #expect(full.isNear(edge, active: true))
        #expect(!full.isNear(CGPoint(x: edge.x + 2, y: edge.y), active: true))
        let empty = RingLayout(count: 0, pet: pet, screen: screen)
        #expect(!empty.isNear(empty.frame.origin, active: true))
    }

    @Test func centresStopBeforeCompressionAcrossRefreshRates() {
        let small = CGRect(x: 11, y: 2, width: 22, height: 22)
        let large = CGRect(x: 2, y: 2, width: 40, height: 40)
        for hz in [30, 60, 120] {
            for open in [true, false] {
                var motion = RingMotion()
                motion.aim(expanded: !open, at: 0, reduced: true)
                motion.aim(expanded: open, at: 0, reduced: false)
                let end = open ? 0.225 : 0.165
                #expect(motion.duration == end)
                let goal = open ? large : small
                var compressed = false
                for step in 0...hz / 4 {
                    let time = Double(step) / Double(hz)
                    motion.advance(to: time)
                    let rect = motion.frame(from: small, to: large)
                    if time >= end * 0.46 {
                        #expect(abs(rect.midY - goal.midY) < 0.00001)
                        #expect(motion.velocity == 0)
                        if rect.width > rect.height + 1 { compressed = true }
                    } else {
                        #expect(motion.strain >= 0)
                    }
                }
                #expect(compressed && !motion.moving)
                #expect(motion.frame(from: small, to: large) == goal)
            }
        }
    }

    @Test func launchStretchesBeforePeakSpeedInBothDirections() {
        let small = CGRect(x: 11, y: 2, width: 22, height: 22)
        let large = CGRect(x: 2, y: 2, width: 40, height: 40)
        for open in [true, false] {
            var motion = RingMotion()
            motion.aim(expanded: !open, at: 0, reduced: true)
            motion.aim(expanded: open, at: 0, reduced: false)
            let travel = motion.duration * 0.46
            let peak = 0.115 * (open ? 1.0 : 0.82)
            motion.advance(to: 0)
            #expect(motion.strain == 0)
            for hz in [120.0, 60.0] {
                motion.advance(to: 1 / hz)
                #expect(motion.strain > (hz == 120 ? 0.04 : 0.08))
                #expect(open ? motion.velocity > 0 : motion.velocity < 0)
            }
            motion.advance(to: travel / 3)
            #expect(abs(motion.strain - peak) < 0.00001)
            let vertical = motion.frame(from: small, to: large)
            let horizontal = motion.frame(from: small.offsetBy(dx: 18, dy: 0), to: large)
            #expect(vertical.height > vertical.width * 1.16)
            #expect(vertical.height == horizontal.width && vertical.width == horizontal.height)
            motion.advance(to: travel / 2)
            #expect(motion.strain > 0 && motion.strain < peak)
            motion.advance(to: travel)
            #expect(abs(motion.strain) < 0.00001)
        }
    }

    @Test func matchesApprovedCompressionAndRecovery() {
        var motion = RingMotion()
        motion.aim(expanded: true, at: 0, reduced: false)
        let end = motion.duration
        motion.advance(to: end * 0.47)
        #expect(motion.value == 1 && motion.moving)
        motion.advance(to: end * 0.63)
        let a = CGRect(x: 11, y: 2, width: 22, height: 22)
        let b = CGRect(x: 2, y: 2, width: 40, height: 40)
        let vertical = motion.frame(from: a, to: b)
        let horizontal = motion.frame(from: a.offsetBy(dx: 18, dy: 0), to: b)
        #expect(abs(vertical.width - 43.22) < 0.001)
        #expect(abs(vertical.height - 35.40) < 0.001)
        #expect(vertical.width == horizontal.height && vertical.height == horizontal.width)
        motion.advance(to: end * 0.835)
        #expect(abs(motion.strain - 0.024) < 0.00001)
        motion.advance(to: end)
        #expect(motion.value == 1 && !motion.moving && motion.strain == 0)
        motion.aim(expanded: false, at: end, reduced: false)
        motion.advance(to: end + motion.duration * 0.5)
        #expect(motion.value == 0 && motion.moving)
        motion.advance(to: end + motion.duration)
        #expect(!motion.moving && motion.value == 0 && motion.strain == 0)
    }

    @Test func glassStaysInsideWindowAndDiscsStaySeparateAtPeak() {
        let screen = CGRect(x: -1200, y: 0, width: 1200, height: 800)
        for origin in [CGPoint(x: -1199, y: 655), CGPoint(x: -132, y: 10)] {
            let pet = CGRect(origin: origin, size: CGSize(width: 132, height: 143))
            let large = RingLayout(count: 7, pet: pet, screen: screen)
            let small = RingLayout(count: 7, pet: pet, screen: screen, compact: true).circles(in: large.frame)
            let bounds = CGRect(origin: .zero, size: large.frame.size)
            var motion = RingMotion()
            motion.aim(expanded: true, at: 0, reduced: false)
            for step in 0...48 {
                motion.advance(to: Double(step) / 120)
                let frames = small.indices.map { motion.frame(from: small[$0], to: large.circles[$0]) }
                let inside = frames.allSatisfy { bounds.contains($0) }
                let separate = frames.indices.allSatisfy { i in
                    frames.prefix(i).allSatisfy { !$0.intersects(frames[i]) }
                }
                #expect(inside && separate)
            }
        }
    }

    @Test func reversalKeepsPositionAndVelocityUntilReducedMotion() {
        var motion = RingMotion()
        motion.aim(expanded: true, at: 10, reduced: false)
        motion.advance(to: 10.03)
        let middle = motion
        #expect(middle.value > 0 && middle.value < 1)
        motion.aim(expanded: false, at: 10.03, reduced: false)
        #expect(motion.strain == middle.strain)
        #expect(motion.value == middle.value && motion.velocity == middle.velocity)
        motion.advance(to: 10.05)
        #expect(motion.velocity < 0)
        let closing = motion
        motion.aim(expanded: true, at: 10.05, reduced: false)
        #expect(motion.strain == closing.strain)
        #expect(motion.value == closing.value && motion.velocity == closing.velocity)
        motion.advance(to: 10.075)
        #expect(motion.velocity > 0)
        motion.aim(expanded: false, at: 10.13, reduced: true)
        #expect(motion.value == 0 && motion.strain == 0 && !motion.moving)
        motion.aim(expanded: true, at: 10.14, reduced: true)
        #expect(motion.value == 1 && !motion.moving)
    }

    @Test func rapidReversalsStayWithinGlassPadding() {
        for interval in [0.008, 0.016, 0.033, 0.05, 0.08, 0.10] {
            var motion = RingMotion()
            for i in 0..<16 {
                let time = Double(i) * interval
                motion.aim(expanded: i.isMultiple(of: 2), at: time, reduced: false)
                for j in 1...10 {
                    motion.advance(to: time + Double(j) * interval / 10)
                    let small = CGRect(x: 11, y: 2, width: 22, height: 22)
                    let full = CGRect(x: 2, y: 2, width: 40, height: 40)
                    let rect = motion.frame(from: small, to: full)
                    #expect(CGRect(x: 0, y: 0, width: 44, height: 44).contains(rect))
                }
            }
            motion.advance(to: 2)
            #expect(!motion.moving && motion.value == 0)
        }
    }

    @Test func compactAndExpandedStayOnSameSide() {
        let screen = CGRect(x: -1200, y: 0, width: 1200, height: 800)
        for y in [10, 300, 615, 655] {
            let pet = CGRect(x: -1190, y: y, width: 132, height: 143)
            for count in [1, 4, 7, 16] {
                let small = RingLayout(count: count, pet: pet, screen: screen, compact: true)
                let large = RingLayout(count: count, pet: pet, screen: screen)
                #expect(large.frame.contains(small.frame))
                #expect(small.circles[0].width == 22)
                #expect(!small.frame.intersects(pet))
                let local = small.circles(in: large.frame)
                for (i, rect) in local.enumerated() {
                    let absolute = rect.offsetBy(dx: large.frame.minX, dy: large.frame.minY)
                    #expect(small.hit(CGPoint(x: absolute.midX, y: absolute.midY)) == i)
                    #expect(large.frame.contains(absolute))
                }
            }
            let empty = RingLayout(count: 0, pet: pet, screen: screen)
            #expect(empty.hit(.zero) == nil)
        }
    }

    @Test func overlaysFollowFullscreenSpaces() {
        let behavior = PetBehavior.overlayBehavior
        #expect(behavior.contains(.canJoinAllSpaces))
        #expect(behavior.contains(.fullScreenAuxiliary))
        #expect(!behavior.contains(.fullScreenNone))
    }
}
