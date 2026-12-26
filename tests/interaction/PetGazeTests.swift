import Foundation
import Testing
@testable import NyaCompanion

struct PetGazeTests {
    private let far = CGPoint(x: -600, y: 0)

    @Test
    func allDirectionsClockwiseFromUp() {
        let eyes = CGPoint(x: -800, y: 400)
        var gaze = PetGaze()
        _ = gaze.pose(mouse: eyes, eyes: eyes, at: 0)
        for index in 0..<17 {
            let angle = Double(index) * .pi / 8
            let mouse = CGPoint(x: eyes.x + 150 * sin(angle), y: eyes.y + 150 * cos(angle))
            let t = Double(index + 1) / 5
            _ = gaze.pose(mouse: mouse, eyes: eyes, at: t)
            let pose = gaze.pose(mouse: mouse, eyes: eyes, at: t + 0.1)
            #expect(pose == index % 16)
        }
    }

    @Test
    func reactsOnlyToNearbyMovementThenRelaxes() {
        var gaze = PetGaze()
        let right = CGPoint(x: 400, y: 0)
        #expect(gaze.pose(mouse: right, eyes: .zero, at: 0) == nil)
        #expect(gaze.pose(mouse: far, eyes: .zero, at: 0.3) == nil)
        #expect(gaze.pose(mouse: right, eyes: .zero, at: 0.4) == nil)
        #expect(gaze.pose(mouse: right, eyes: .zero, at: 0.5) == 4)
        #expect(gaze.pose(mouse: right, eyes: .zero, at: 1.5) == nil)
        _ = gaze.pose(mouse: right, eyes: .zero, at: 2)
        #expect(gaze.pose(mouse: CGPoint(x: 399, y: 0), eyes: .zero, at: 2.2) == nil)
    }

    @Test
    func stabilizesNearEyesAndAtDirectionBoundary() {
        var gaze = PetGaze(releasedAt: 0)
        #expect(gaze.pose(mouse: CGPoint(x: 5, y: -2), eyes: .zero, at: 0) == nil)
        #expect(gaze.pose(mouse: CGPoint(x: 0, y: 100), eyes: .zero, at: 0.1) == 0)
        #expect(gaze.pose(mouse: CGPoint(x: -21, y: 100), eyes: .zero, at: 0.2) == 0)
        #expect(gaze.pose(mouse: CGPoint(x: -32, y: 100), eyes: .zero, at: 0.3) == 15)
        #expect(gaze.pose(mouse: CGPoint(x: -19, y: 100), eyes: .zero, at: 0.4) == 15)
    }

    @Test
    func releaseFollowsBeyondRadiusForOneAndAHalfSeconds() {
        var gaze = PetGaze(releasedAt: 10)
        #expect(gaze.pose(mouse: far, eyes: .zero, at: 10) == 12)
        let down = CGPoint(x: 0, y: -800)
        #expect(gaze.pose(mouse: down, eyes: .zero, at: 11.49) == 8)
        #expect(gaze.pose(mouse: down, eyes: .zero, at: 11.51) == nil)
    }

    @Test
    func idleGlancesBothWaysThenRestartsTheWait() throws {
        var gaze = PetGaze()
        func nextSide(from start: Double) -> Double? {
            stride(from: start, through: start + 91, by: 0.05).first {
                gaze.pose(mouse: far, eyes: .zero, at: $0) != nil
            }
        }
        let time = try #require(nextSide(from: 0))
        #expect((30...90.05).contains(time))
        let pose = gaze.pose(mouse: far, eyes: .zero, at: time)
        let first = try #require(pose)
        #expect(first == 4 || first == 12)
        #expect(gaze.pose(mouse: far, eyes: .zero, at: time + 0.6) == nil)
        #expect(gaze.pose(mouse: far, eyes: .zero, at: time + 1) == 16 - first)
        #expect(gaze.pose(mouse: far, eyes: .zero, at: time + 1.4) == nil)
        let again = try #require(nextSide(from: time + 1.5))
        #expect(again - time >= 31.5)
        let up = CGPoint(x: 0, y: 100)
        #expect(gaze.pose(mouse: up, eyes: .zero, at: again + 0.1) == nil)
        #expect(gaze.pose(mouse: up, eyes: .zero, at: again + 0.2) == 0)
    }
}
