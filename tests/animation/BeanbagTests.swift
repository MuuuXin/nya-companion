import Foundation
import Testing
import CoreGraphics
@testable import NyaCompanion

struct BeanbagTests {
    let clock = Date(timeIntervalSince1970: 1704067202)
    let reset = Date(timeIntervalSince1970: 1704075840)
    private func display(_ used: Double) -> QuotaDisplay {
        QuotaDisplay(QuotaReading(reported: clock, reset: reset, used: used), at: clock)
    }

    private let denied = Data(#"{"timestamp":"2024-01-01T00:00:02.500Z","type":"event_msg","payload":{"type":"task_complete","turn_id":"t","error":{"codex_error_info":"usage_limit_exceeded"}}}"#.utf8)
    private let snapshot = #"{"timestamp":"2024-01-01T00:00:00.000Z","type":"event_msg","payload":{"type":"token_count","rate_limits":{"limit_id":"codex","primary":{"used_percent":99,"window_minutes":300,"resets_at":1704075840},"secondary":{"used_percent":50,"window_minutes":10080,"resets_at":1704412800}}}}"#

    @Test func denialFollowsRoundedSnapshotInEitherScanOrder() throws {
        let decoder = RolloutDecoder()
        let snapshotData = Data(snapshot.utf8)
        let premium = Data(#"{"timestamp":"2024-01-01T00:00:02.000Z","type":"event_msg","payload":{"type":"token_count","rate_limits":{"limit_id":"premium","primary":null,"secondary":null}}}"#.utf8)
        for order in [[snapshotData,premium,denied],[denied,premium,snapshotData]] {
            var tracker = QuotaTracker()
            for line in order { _ = tracker.consume(line, decoder: decoder, now: reset) }
            let reading = try #require(tracker.reading)
            #expect(reading.used == 100)
            #expect(reading.reset == reset)
            #expect(QuotaDisplay(reading, at: reading.reported).dial == "2:24")
            #expect(QuotaDisplay(reading, at: reset.addingTimeInterval(-25)).dial == "＜1分")
            #expect(QuotaDisplay(reading, at: reset).usage == nil)
            let restored = snapshot.replacingOccurrences(of: "2024-01-01T00:00:00.000Z", with: "2024-01-01T09:00:00.000Z")
                .replacingOccurrences(of: "1704075840", with: "1704106800").replacingOccurrences(of: ":99,", with: ":1,")
            _ = tracker.consume(Data(restored.utf8), decoder: decoder, now: reset.addingTimeInterval(26000))
            #expect(tracker.reading?.label == "99%")
        }
    }

    @Test func noFalseExhaustion() {
        let decoder = RolloutDecoder()
        for sample in [snapshot, snapshot.replacingOccurrences(of: ":50,",with: ":100,"),
                       snapshot.replacingOccurrences(of: ":99,",with: ":34,")] {
            var tracker = QuotaTracker()
            _ = tracker.consume(Data(sample.utf8), decoder: decoder, now: reset)
            #expect(tracker.reading?.used != 100)
            let error = sample == snapshot ? Data(String(decoding: denied,as: UTF8.self)
                .replacingOccurrences(of:"usage_limit_exceeded",with:"rate_limit_exceeded").utf8) : denied
            _ = tracker.consume(error, decoder: decoder, now: reset)
            #expect(tracker.reading?.used != 100)
        }
    }

    @Test func settlesOnceAfterTaskAndResumes() {
        var pet = Beanbag()
        func frame(_ t: Double, _ a: Activity = .idle) -> Beanbag.Frame? {
            pet.frame(at:t, activity:a, reduced:false)
        }
        pet.update(display(99), at:0)
        #expect(frame(0) == nil)
        pet.update(display(100), at:1)
        #expect(frame(1,.running) == nil)
        #expect(frame(2,.waiting) == nil)
        #expect(frame(3,.failed) == nil)
        #expect([4.0,4.2,4.4,5.1].map { frame($0) } == [.hop,.airborne,.falling,.resting])
        pet.update(display(100), at:7)
        #expect(frame(7) == .resting)
        pet.update(QuotaDisplay(nil,at:reset),at:11)
        #expect([11.0,11.25,11.89,11.91,12.11,12.35].map { frame($0) } ==
                [.stretch,.rubEyes,.rubEyes,.sitting,.standing,nil])
        pet.update(display(1),at:13)
        #expect(frame(13) == nil)
        #expect(frame(14,.running) == nil)
    }

    @Test func exhaustionContinuesFromTypingWithoutStandingUp() {
        for night in [false, true] {
            var pet = Beanbag()
            pet.update(display(99), at: 0)
            #expect(pet.frame(at: 0, activity: .running, reduced: false, night: night) == nil)
            pet.update(display(100), at: 1)
            #expect(pet.frame(at: 1, activity: .running, reduced: false, night: night) == nil)
            var frames: [Beanbag.Frame] = []
            for tick in 0...60 {
                let now = 2 + Double(tick) / 30
                if tick == 10 { pet.update(display(100), at: now) }
                let frame = pet.frame(at: now, activity: .idle, reduced: false, night: night)
                #expect(frame != nil)
                if let frame, frame != frames.last { frames.append(frame) }
            }
            let expected: [Beanbag.Frame] = night
                ? [.pauseTyping, .closing, .closed, .pushOff, .airborne, .falling, .resting, .leaning, .onSide, .asleep]
                : [.pauseTyping, .closing, .closed, .pushOff, .airborne, .falling, .resting]
            #expect(frames == expected)
        }
    }

    @Test func resultDuringExhaustionDoesNotInterruptTheJump() {
        for result: Activity in [.jumping, .failed] {
            var pet = Beanbag()
            pet.update(display(99), at: 0)
            _ = pet.frame(at: 0, activity: .running, reduced: false)
            pet.update(display(100), at: 1)
            let frames = [1.0, 1.15, 1.4, 1.6, 1.75, 1.93, 2.1, 2.2].map {
                pet.frame(at: $0, activity: result, reduced: false)
            }
            #expect(frames == [.pauseTyping, .closing, .closed, .pushOff, .airborne, .falling, .resting, .resting])
            #expect(pet.frame(at: 2.3, activity: .idle, reduced: false) == .resting)
        }
    }

    @Test func deskRecoveryAndReducedMotionSkipTheLeap() {
        var pet = Beanbag()
        pet.update(display(99), at: 0)
        _ = pet.frame(at: 0, activity: .running, reduced: false)
        pet.update(display(100), at: 1)
        var reduced = pet
        #expect(reduced.frame(at: 1, activity: .idle, reduced: true) == .resting)
        #expect(pet.frame(at: 1, activity: .idle, reduced: false) == .pauseTyping)
        #expect(pet.frame(at: 1.3, activity: .idle, reduced: false) == .closed)
        pet.update(display(0), at: 1.35)
        #expect(pet.frame(at: 1.36, activity: .running, reduced: false) == nil)
    }

    @Test func laptopOnlyWhenActuallyWorking() {
        var pet = Beanbag()
        pet.update(display(100),at:0)
        pet.update(display(1),at:2)
        #expect([2.0,2.25,2.89,2.91,3.39,3.81].map {
            pet.frame(at:$0,activity:.running,reduced:false)
        } == [.stretch,.rubEyes,.rubEyes,.ribbon,.laptop,nil])
        pet.update(display(100),at:5)
        pet.update(QuotaDisplay(nil,at:reset),at:6)
        #expect(pet.frame(at:6,activity:.idle,reduced:false) == nil)
    }

    @Test func stepsAndBothSides() {
        let swing = Beanbag.Swing(start:0,leftFirst:true,both:true)
        let times = [0.01,0.17,0.30,0.63,0.85,0.93]
        #expect(times.map { swing.frame(at:$0) } ==
            [.leftLow,.leftMid,.leftUp,.leftMid,.leftLow,.resting])
        #expect(times.map { swing.frame(at:$0+1.12) } ==
            [.rightLow,.rightMid,.rightUp,.rightMid,.rightLow,nil])
        let single = Beanbag.Swing(start:0,leftFirst:false,both:false)
        #expect(single.frame(at:0.30) == .rightUp)
        #expect(single.frame(at:1.30) == nil)
    }

    @Test func swingsOnlyAfterExhaustionAndReschedules() throws {
        var pet = Beanbag()
        func frame(_ t: Double) -> Beanbag.Frame? {
            pet.frame(at:t,activity:.idle,reduced:false)
        }
        pet.update(display(99),at:0)
        #expect(frame(10) == nil)
        pet.update(display(100),at:11)
        #expect(frame(11) == .hop)
        #expect(frame(13) == .resting)
        let first = try #require(stride(from:13.0,through:19.05,by:0.025).first { frame($0) != .resting })
        #expect((3...6.03).contains(first-13))
        #expect([.leftMid,.rightMid].contains(frame(first+0.15)))
        let settled = try #require(stride(from:first+1.2,through:first+2.1,by:0.025)
            .first { frame($0) == .resting })
        let again = try #require(stride(from:settled+0.025,through:settled+18.1,by:0.025).first { frame($0) != .resting })
        #expect((8...18.04).contains(again-settled))
        pet.update(display(100),at:again)
        #expect([.leftUp,.rightUp].contains(frame(again+0.4)))
        pet.update(QuotaDisplay(nil,at:reset),at:again+0.5)
        #expect(frame(again+0.5) == .stretch)
        #expect(frame(again+2.6) == nil)
    }

    @Test func inbetweensKeepTheRestingPoseStill() throws {
        let assets = TestResources.builtIn
        let atlas = try BeanbagAtlas(url: assets.sofa, patsURL: assets.sofaPats, leapURL: assets.sofaLeap)
        func pixels(_ pose: Beanbag.Frame) throws -> [UInt32] {
            let ctx = try #require(CGContext(data: nil, width: 192, height: 208, bitsPerComponent: 8,
                bytesPerRow: 768, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            ctx.draw(atlas.frames[pose.rawValue], in: CGRect(x: 0, y: 0, width: 192, height: 208))
            let bytes = try #require(ctx.data)
            return Array(UnsafeBufferPointer(start: bytes.assumingMemoryBound(to: UInt32.self), count: 192*208))
        }
        let still = try pixels(.resting)
        let steps: [[Beanbag.Frame]] = [[.leftLow, .leftMid, .leftUp], [.rightLow, .rightMid, .rightUp]]
        for (side, frames) in steps.enumerated() {
            let drawings = try frames.map(pixels)
            let bounds = side == 0 ? 72...98 : 94...121
            #expect(Set(drawings + [still]).count == 4)
            for drawing in drawings.prefix(2) {
                let changed = still.indices.filter { still[$0] != drawing[$0] }
                #expect(changed.allSatisfy { bounds.contains($0 % 192) && (156...186).contains($0 / 192) })
            }
        }
    }

    @Test func startupReducedMotionAndExit() throws {
        var pet = Beanbag()
        pet.update(display(100),at:0)
        #expect(pet.frame(at:0,activity:.idle,reduced:false) == .resting)
        #expect(pet.frame(at:3.3,activity:.idle,reduced:true) == .resting)
        pet.update(nil,at:4)
        #expect(pet.frame(at:4,activity:.idle,reduced:false) == nil)
        let assets = TestResources.builtIn
        let atlas = try BeanbagAtlas(url: assets.sofa, patsURL: assets.sofaPats, leapURL: assets.sofaLeap)
        #expect(atlas.frames.count == 16)
        #expect(atlas.frames.allSatisfy { $0.width == 192 && $0.height == 208 })
    }

    @Test func daytimeNapAndReturn() throws {
        var pet = Beanbag()
        func pose(_ t: Double) -> Beanbag.Frame? {
            pet.frame(at: t, activity: .idle, reduced: false)
        }
        pet.update(display(100), at: 0)
        #expect(pose(0) == .resting)
        // Skip past the latest scheduled swing and turn.
        #expect(pose(61) == .resting)
        #expect(pose(62.3) == .leaning)
        #expect(pose(62.6) == .onSide)
        #expect(pose(63) == .asleep)
        pet.update(display(100), at: 70)
        let wake = try #require(stride(from: 70.0, through: 103.1, by: 0.05)
            .first { pose($0) != .asleep })
        #expect((20...40.05).contains(wake - 63))
        #expect(pose(wake) == .onSide)
        #expect(pose(wake + 0.4) == .leaning)
        #expect(pose(wake + 0.6) == .resting)
        #expect(pose(wake + 1.2) == .resting)
        #expect(pose(wake + 62) == .resting)
        #expect(pose(wake + 64) == .asleep)
    }

    @Test func napAcrossDuskAndQuotaReset() {
        var pet = Beanbag()
        pet.update(display(100), at: 0)
        for t in [0.0, 61.0, 63.0] {
            _ = pet.frame(at: t, activity: .idle, reduced: false)
        }
        var overnight = pet
        #expect(overnight.frame(at: 64, activity: .idle, reduced: false, night: true) == .asleep)
        #expect(overnight.frame(at: 3600, activity: .idle, reduced: false, night: true) == .asleep)
        #expect(overnight.frame(at: 3601, activity: .idle, reduced: false) == .onSide)
        var reduced = pet
        #expect(reduced.frame(at: 64, activity: .idle, reduced: true) == .resting)
        pet.update(display(0), at: 65)
        #expect(pet.frame(at: 65, activity: .idle, reduced: false) == .onSide)
        #expect(pet.frame(at: 65.5, activity: .idle, reduced: false) == .rubEyes)
        #expect(pet.frame(at: 67, activity: .idle, reduced: false) == nil)
    }

    @Test func turnAndLongSleep() {
        var pet = Beanbag()
        func pose(_ t: Double) -> Beanbag.Frame? {
            pet.frame(at: t, activity: .idle, reduced: false, night: true)
        }
        pet.update(display(95), at: 0)
        pet.update(display(100), at: 1)
        let settle: [Beanbag.Frame?] = [.hop, .airborne, .resting, .leaning, .asleep, .asleep, .asleep]
        #expect([1.0, 1.25, 1.6, 2.0, 2.5, 3.0, 3600.0].map(pose) == settle)
        pet.update(display(0), at: 3601)
        let wake: [Beanbag.Frame?] = [.onSide, .leaning, .rubEyes, .sitting, .standing, nil]
        #expect([3601.0, 3601.3, 3601.6, 3602.2, 3602.4, 3602.7].map(pose) == wake)
    }

    @Test func sleepPriorityAndDawn() {
        var pet = Beanbag()
        pet.update(display(100), at: 0)
        #expect(pet.frame(at: 0, activity: .idle, reduced: false, night: true) == .asleep)
        #expect(pet.frame(at: 1, activity: .waiting, reduced: false, night: true) == nil)
        #expect(pet.frame(at: 2, activity: .idle, reduced: true, night: true) == .asleep)
        #expect(pet.frame(at: 3, activity: .idle, reduced: false) == .onSide)
        #expect(pet.frame(at: 3.4, activity: .idle, reduced: false) == .leaning)
        #expect(pet.frame(at: 4, activity: .idle, reduced: false) == .resting)
    }
}

extension BeanbagTests {
    @Test func finishesThePatBeforeRollingButQuotaRecoveryTakesPriority() {
        var pet = Beanbag()
        pet.update(display(100), at: 0)
        func pose(_ time: Double, petting: Bool = false) -> Beanbag.Frame? {
            pet.frame(at: time, activity: .idle, reduced: false, petting: petting)
        }
        #expect(pose(0) == .resting)
        #expect(pose(61, petting: true) == .resting)
        #expect(pose(63) == .resting)
        #expect(pose(64.4, petting: true) == .resting)
        #expect(pose(64.45) == .leaning)
        #expect(pose(64.74) == .onSide)
        #expect(pose(65.1) == .asleep)
        #expect(pose(106, petting: true) == .asleep)
        var expired = pet
        expired.update(display(0), at: 106.1)
        #expect(expired.frame(at: 106.1, activity: .idle, reduced: false, petting: true) == .onSide)
        #expect(pose(106.2) == .onSide)
        #expect(pose(106.6) == .leaning)
    }

    @Test func sofaPatArtIsRegisteredAndMatchesEverySwing() throws {
        let art = try TestResources.builtIn.load()
        func pixels(_ image: CGImage) throws -> Data {
            let ctx = try #require(CGContext(data: nil, width: 192, height: 208, bitsPerComponent: 8,
                bytesPerRow: 768, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: 192, height: 208))
            return Data(bytes: ctx.data!, count: 768 * 208)
        }
        #expect(art.sofa.pats.count == 40)
        for frame in Beanbag.Frame.patRows {
            let base = try pixels(art.sofa.image(frame, poses: art.poses))
            var unique = Set<Data>()
            for index in 0...5 {
                let cel = art.sofa.image(frame, poses: art.poses, pat: .init(frame: index))
                #expect(cel.width == 192 && cel.height == 208)
                let bytes = try pixels(cel)
                let stationary = (frame == .asleep ? 155 : 140) * 768
                #expect(bytes[stationary...] == base[stationary...])
                #expect(bytes != base)
                let border = (0..<208).allSatisfy { y in
                    bytes[768 * y + 3] < 32 && bytes[768 * y + 767] < 32
                }
                #expect(border)
                unique.insert(bytes)
            }
            #expect(unique.count == 5)
        }
        for state: Beanbag.Frame in [.onSide, .leaning, .standing, .stretch, .laptop, .rubEyes] {
            #expect(state.patHead == nil)
            #expect(art.sofa.image(state, poses: art.poses, pat: .init(frame: 2)) === art.sofa.image(state, poses: art.poses))
        }
        #expect(Beanbag.Frame.asleep.patHead == .sleeping)
        #expect(Beanbag.Frame.leftUp.patHead == .reclining)
    }

    @Test func restingPatsKeepTheHairKnotCloseToTheCushion() throws {
        let art = try TestResources.builtIn.load()
        // Track dark outline pixels at the knot. The old sleeping drawing lifted
        // the entire head off the sleeve, even though her arm stayed still.
        func knot(_ image: CGImage, in area: CGRect) throws -> CGPoint {
            let tile = try #require(image.cropping(to: area))
            let ctx = try #require(CGContext(data: nil, width: tile.width, height: tile.height,
                bitsPerComponent: 8, bytesPerRow: tile.width * 4, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            ctx.draw(tile, in: CGRect(origin: .zero, size: area.size))
            let p = ctx.data!.assumingMemoryBound(to: UInt8.self)
            var count = 0, sumX = 0, sumY = 0
            for i in 0..<(tile.width * tile.height) {
                if p[i*4+3] > 128 && p[i*4+1] < 98 {
                    count += 1
                    sumX += i % tile.width
                    sumY += i / tile.width
                }
            }
            try #require(count > 180)
            return CGPoint(x: CGFloat(sumX) / CGFloat(count), y: CGFloat(sumY) / CGFloat(count))
        }
        for state: Beanbag.Frame in [.resting, .asleep] {
            let area = state == .resting ? CGRect(x: 121, y: 77, width: 32, height: 26) :
                CGRect(x: 147, y: 99, width: 28, height: 38)
            let origin = try knot(art.sofa.image(state, poses: art.poses), in: area)
            for index in 0..<6 {
                let image = art.sofa.image(state, poses: art.poses, pat: .init(frame: index))
                let center = try knot(image, in: area)
                #expect(hypot(center.x - origin.x, center.y - origin.y) < 3)
            }
        }
    }
}
