import CoreGraphics
import Foundation
import Testing
@testable import NyaCompanion

struct PetPatTests {
    private struct Hand {
        var pat = PetPat()
        mutating func move(_ x: CGFloat, _ t: Double, y: CGFloat = 44, tap: Bool = false,
                           work: Activity = .idle, pressed: Bool = false,
                           enabled: Bool = true, reduced: Bool = false) -> PetPat.Reaction? {
            let p = CGPoint(x: x, y: y)
            return pat.update(mouse: p, bounds: CGRect(x: 0, y: 0, width: 132, height: 143),
                              at: t, activity: work, enabled: enabled,
                              pressed: pressed, tap: tap ? p : nil, reduced: reduced)
        }
    }

    @Test func ordinaryGazeAndJitter() {
        var h = Hand()
        for (i, x) in [0, 24, 41, 60, 77, 93, 102, 118, 130].enumerated() {
            #expect(h.move(CGFloat(x), Double(i) / 30) == nil)
            #expect(!h.pat.holdingGaze)
        }
        for i in 0...60 {
            #expect(h.move(67 + CGFloat(i % 8), 1 + Double(i) / 30) == nil)
        }
    }

    @Test func shortReversalOnlyPausesGaze() {
        var h = Hand()
        _ = h.move(35, 0)
        _ = h.move(72, 0.1)
        #expect(h.move(67, 0.16) == nil)
        #expect(h.pat.holdingGaze)
        #expect(h.move(67, 0.26) == nil)
        #expect(!h.pat.holdingGaze)
        #expect(h.move(36, 0.6) == nil)
    }

    @Test func headStrokeThenRelease() {
        var h = Hand()
        #expect(h.move(48, 0) == nil)
        #expect(h.move(64, 0.1) == nil)
        #expect(h.move(49, 0.15) == nil)
        #expect(h.move(48, 0.2) != nil)
        #expect(h.move(130, 0.45)?.frame == 1)
        #expect(h.move(130, 0.55)?.frame == 0)
        #expect(h.move(130, 1.31) == nil)
        #expect(!h.pat.holdingGaze)
    }

    @Test func ignoresFaceVerticalMovesDiscontinuitiesAndDragging() {
        for y: CGFloat in [8, 79, 110] {
            var h = Hand()
            for i in 0...10 {
                #expect(h.move(i % 2 == 0 ? 55 : 85, Double(i) / 10, y: y, tap: i == 10) == nil)
            }
        }
        var h = Hand()
        _ = h.move(55, 0, y: 30)
        _ = h.move(75, 0.1, y: 57)
        #expect(h.move(55, 0.2, y: 30) == nil)
        _ = h.move(55, 1)
        _ = h.move(90, 1.1)
        _ = h.move(120, 1.2)
        #expect(h.move(55, 1.3) == nil)
        for i in 0...10 {
            #expect(h.move(i % 2 == 0 ? 50 : 90, 2 + Double(i) / 10, pressed: true) == nil)
        }
        #expect(h.move(66, 4, tap: true) != nil)
        #expect(h.move(50, 4.1, enabled: false) == nil)
        #expect(h.move(66, 4.2) == nil)
    }

    @Test func taskPriority() {
        for activity: Activity in [.waiting, .failed, .jumping] {
            var h = Hand()
            #expect(h.move(65, 0, tap: true, work: .running) != nil)
            #expect(h.move(65, 0.1, tap: true, work: activity) == nil)
            #expect(h.move(65, 0.2) == nil)
        }
    }

    @Test func followsHorizontalMotionAndCentresBeforeRelease() {
        var h = Hand()
        _ = h.move(35, 0)
        _ = h.move(85, 0.12)
        _ = h.move(35, 0.26)
        let frames = [36, 37, 55, 66, 81, 95, 96, 63, 66].enumerated().map { i, x in
            h.move(CGFloat(x), 0.34 + 0.08 * Double(i))?.frame
        }
        #expect(frames == [1, 2, 1, 0, 4, 5, 5, 4, 0])
        #expect(h.move(66, 1.6)?.frame == 0)
        #expect(h.move(66, 1.8) == nil)
    }

    @Test func tapPlaysBothSides() {
        var h = Hand()
        #expect(h.move(40, 0, tap: true)?.frame == 0)
        #expect(h.move(40, 0.23)?.frame == 2)
        #expect(h.move(40, 0.76)?.frame == 5)
        #expect(h.move(40, 1.03)?.frame == 0)
        #expect(h.move(40, 1.11) == nil)
    }

    @Test func reducedMotionIsStaticAndExpires() {
        var h = Hand()
        let first = h.move(70, 0, tap: true, reduced: true)
        #expect(first?.frame == 0)
        #expect(first == h.move(70, 0.8, reduced: true))
        #expect(h.move(70, 1.11, reduced: true) == nil)
        #expect(PetPose.doze(at: 2, reduced: true) == PetPose.doze(at: 9, reduced: true))
    }

    @Test func breathingNodAndRecovery() {
        let sequence = [0.0, 1, 2.5, 4, 4.4, 5, 6, 11.8, 12].map {
            PetPose.doze(at: $0, reduced: false).frame
        }
        #expect(sequence == [0, 1, 2, 3, 4, 1, 5, 0, 0])
    }

    private func atlas() throws -> PetPoseAtlas {
        let assets = TestResources.builtIn
        return try PetPoseAtlas(url: assets.poses, workURL: assets.workPats, coffeeURL: assets.coffee)
    }

    @Test func workingHeadAndTypingBeatAreIndependent() {
        func choose(_ pat: Int?, _ beat: Int, working: Bool = true, reduced: Bool = false) -> PetPose? {
            PetPose.choose(pat: pat.map { .init(frame: $0) }, sleep: nil, working: working,
                           typingFrame: beat, reduced: reduced)
        }
        let directions: [PetPose.Lean] = [.center, .slightLeft, .left, .center, .slightRight, .right]
        for beat in 0..<6 {
            #expect(choose(nil, beat) == nil)
            for (i, lean) in directions.enumerated() {
                #expect(choose(i, beat) == PetPose(row: .typingPet, frame: beat, lean: lean))
                #expect(choose(i, beat, working: false) == PetPose(row: .petting, frame: i))
                #expect(choose(i, beat, reduced: true) == PetPose(row: .typingPet, frame: 0))
            }
        }
    }

    private func pixels(_ image: CGImage, _ rect: CGRect) throws -> Data {
        let part = try #require(image.cropping(to: rect))
        let bytes = part.width * 4
        let context = try #require(CGContext(data: nil, width: part.width, height: part.height,
            bitsPerComponent: 8, bytesPerRow: bytes, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(part, in: CGRect(origin: .zero, size: rect.size))
        return Data(bytes: context.data!, count: bytes * part.height)
    }

    @Test func typingMovesEachHandWhileTheClosedSmileStaysStill() throws {
        let sheet = try atlas()
        var heads = Set<Data>()
        for lean in PetPose.Lean.allCases {
            let cels = (0..<6).map { sheet[PetPose(row: .typingPet, frame: $0, lean: lean)] }
            let faces = try cels.map { try pixels($0, CGRect(x: 0, y: 0, width: 384, height: 284)) }
            #expect(Set(faces).count == 1)
            heads.insert(faces[0])
            let near = try cels.map { try pixels($0, CGRect(x: 180, y: 290, width: 92, height: 92)) }
            let far = try cels.map { try pixels($0, CGRect(x: 97, y: 284, width: 78, height: 44)) }
            #expect(Set(near).count == 2)
            #expect(Set(far).count == 3)
            for i in 0..<6 {
                #expect((near[i] != near[0]) == (i == 1))
                #expect((far[i] != far[0]) == (i == 2 || i == 4))
            }
            // A fine coral curve with no white fill, including at the tilted extremes.
            let (x, y) = (177, 273)
            let mouth = try pixels(cels[0], CGRect(x: x - 11, y: y - 5, width: 22, height: 10))
            var white = 0, coral = 0
            for k in stride(from: 0, to: mouth.count, by: 4) {
                if min(mouth[k], mouth[k+1], mouth[k+2]) > 248 { white += 1 }
                if Int(mouth[k]) - Int(mouth[k+1]) > 55 { coral += 1 }
            }
            #expect(white == 0 && coral >= 10)
        }
        #expect(heads.count == 5)
    }

    @Test func changingWorkTiltKeepsEachTypingPoseAnchored() throws {
        let sheet = try atlas()
        for beat in 0..<6 {
            let bodies = try PetPose.Lean.allCases.map { lean in
                let frame = sheet[PetPose(row: .typingPet, frame: beat, lean: lean)]
                return try pixels(frame, CGRect(x: 100, y: 284, width: 170, height: 120))
            }
            #expect(Set(bodies).count == 1)
        }
    }

    @Test func tappingWhileTypingTraversesBothIntermediatePoses() {
        for left in [true, false] {
            var hand = Hand()
            let sequence = (0...32).compactMap { i -> PetPose.Lean? in
                let pat = hand.move(left ? 45 : 87, Double(i)/30, tap: i == 0, work: .running)
                return PetPose.choose(pat: pat, sleep: nil, working: true, typingFrame: i % 6, reduced: false)?.lean
            }
            let changes = sequence.reduce(into: [PetPose.Lean]()) { if $0.last != $1 { $0.append($1) } }
            let toLeft: [PetPose.Lean] = [.slightLeft, .left, .slightLeft, .center]
            let toRight: [PetPose.Lean] = [.slightRight, .right, .slightRight, .center]
            #expect(changes == [.center] + (left ? toLeft + toRight : toRight + toLeft))
        }
    }

    @Test func nightSteamFollowsTwoTypingCyclesAndRespectsReducedMotion() throws {
        let sheet = try atlas()
        func steam(_ i: Int, reduced: Bool = false) -> CGImage {
            sheet.coffeeImage(typingFrame: i % 6, cycle: i / 6, reduced: reduced)
        }
        var wisps = Set<Data>()
        for i in 0..<12 {
            let frame = steam(i)
            #expect(frame === steam(i+12))
            #expect(steam(i, reduced: true) === steam(0))
            wisps.insert(try pixels(frame, CGRect(x: 150, y: 132, width: 33, height: 39)))
            let face = try pixels(frame, CGRect(x: 0, y: 0, width: 138, height: 208))
            #expect(face.allSatisfy { $0 == 0 })
        }
        #expect(wisps.count == 12)
    }

    @Test func completeFramesLoadAndHaveClearMargins() throws {
        let sheet = try atlas()
        for row in PetPose.Row.allCases {
            var unique = Set<Data>()
            for i in 0..<6 {
                let image = sheet[PetPose(row: row, frame: i)]
                let scale = row == .typingPet ? 2 : 1
                #expect(image.width == 192 * scale && image.height == 208 * scale)
                let buffer = try #require(CGContext(data: nil, width: 192, height: 208, bitsPerComponent: 8,
                    bytesPerRow: 768, space: CGColorSpaceCreateDeviceRGB(),
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
                buffer.draw(image, in: CGRect(x: 0, y: 0, width: 192, height: 208))
                let data = Data(bytes: buffer.data!, count: 768 * 208)
                var ink = 0, border = 0
                for y in 0..<208 {
                    for x in 0..<192 where data[(y * 192 + x) * 4 + 3] > 32 {
                        ink += 1
                        if x < 2 || x >= 190 || y < 2 || y >= 206 { border += 1 }
                    }
                }
                #expect(ink > 9000)
                #expect(border == 0)
                unique.insert(data)
            }
            #expect(unique.count == (row == .typingPet ? 4 : 6))
        }
    }
}
