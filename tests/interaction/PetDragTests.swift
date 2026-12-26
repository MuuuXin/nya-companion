import Foundation
import Testing
@testable import NyaCompanion

struct PetDragTests {
    @Test
    func bundledRunKeepsItsBeatWhenTurningAndReloading() throws {
        let assets = TestResources.builtIn
        let timing = assets.timing
        let atlas = assets.atlas
        let hd = assets.run
        var slot = PetArtSlot(try PetArt.load(atlas: atlas, timing: timing, dragAtlas: hd))
        var drag = PetDrag(mouse: .zero, origin: .zero)
        var mouse = CGPoint.zero
        for step in 0..<16 {
            // Reverse the drag partway through each cycle without restarting it.
            let now = Double(step) * 0.1
            let goingRight = (3..<11).contains(step)
            mouse.x += goingRight ? 8 : -8
            _ = drag.move(to: mouse, at: now)
            let run = try #require(drag.running(at: now + 0.05))
            #expect(run.direction == (goingRight ? .right : .left))
            let animation = try #require(slot.art.animations[run.direction.rawValue])
            #expect(animation.frames.count == 8)
            #expect(animation.timing.frame(at: run.elapsed) == step % 8)
            #expect(animation.frames.allSatisfy { $0.width == 384 && $0.height == 416 })
        }
        #expect(slot.art[.running].frames[0].width == 192)
        let custom = TestResources.standard
        try slot.reload(atlas: custom, timing: timing)
        #expect(slot.art.animations["running-left"]?.frames.first?.width == 192)
        #expect(throws: ConfigurationError.self) {
            try slot.reload(atlas: atlas, timing: timing, dragAtlas: custom)
        }
        #expect(slot.art.animations["running-right"]?.frames.first?.width == 192)
        try slot.reload(atlas: atlas, timing: timing, dragAtlas: hd)
        #expect(slot.art.animations["running-right"]?.frames.first?.width == 384)
    }

    @Test
    func clickAndSmallTremorStayStill() {
        var drag = PetDrag(mouse: .zero, origin: .zero)
        #expect(drag.running(at: 0) == nil)
        #expect(drag.move(to: CGPoint(x: 2, y: -1), at: 0.1) == nil)
        #expect(drag.running(at: 0.1) == nil)
    }

    @Test
    func draggingPreservesGrabPointAndStrideWhenTurning() throws {
        var drag = PetDrag(mouse: CGPoint(x: 50, y: 100), origin: CGPoint(x: 10, y: 30))
        #expect(drag.move(to: CGPoint(x: -50, y: 80), at: 1) == CGPoint(x: -90, y: 10))
        #expect(drag.running(at: 1)?.direction == .left)
        for x in [-49, -48] {
            _ = drag.move(to: CGPoint(x: x, y: 120), at: 1.1)
            #expect(drag.running(at: 1.1)?.direction == .left)
        }
        #expect(drag.move(to: CGPoint(x: -47, y: 130), at: 1.2) == CGPoint(x: -87, y: 60))
        let run = try #require(drag.running(at: 1.25))
        #expect(run.direction == .right)
        #expect(run.elapsed == 0.25)
    }

    @Test
    func verticalDragPausesAndResumesWithoutLosingDirection() {
        var drag = PetDrag(mouse: .zero, origin: .zero)
        _ = drag.move(to: CGPoint(x: 0, y: 10), at: 0)
        #expect(drag.running(at: 0)?.direction == .right)
        _ = drag.move(to: CGPoint(x: -10, y: 10), at: 0.1)
        #expect(drag.move(to: CGPoint(x: -10, y: 10), at: 0.25) == nil)
        #expect(drag.running(at: 0.3) == nil)
        _ = drag.move(to: CGPoint(x: -10, y: 80), at: 1)
        #expect(drag.running(at: 1)?.direction == .left)
        #expect(drag.running(at: 1)?.elapsed == 0)
    }
}
