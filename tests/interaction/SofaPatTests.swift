import CoreGraphics
import Foundation
import Testing
@testable import NyaCompanion

struct SofaPatTests {
    private struct Gesture {
        var pat = PetPat()
        mutating func sample(_ head: PetPat.Head?, _ x: CGFloat, _ y: CGFloat, _ t: Double,
                             tap: Bool = false, reduced: Bool = false, dragging: Bool = false,
                             activity: Activity = .idle) -> Int? {
            let p = CGPoint(x: x, y: y)
            return pat.update(mouse: p, bounds: CGRect(x: 0, y: 0, width: 132, height: 143),
                              at: t, activity: activity, enabled: !dragging, pressed: dragging,
                              tap: tap ? p : nil, reduced: reduced, head: head)?.frame
        }
    }

    @Test func tapFollowsTheHeadAndStopsAtTheSleeve() {
        var g = Gesture()
        #expect(g.sample(.reclining, 65, 92, 0, tap: true) == nil)
        #expect(g.sample(.sleeping, 48, 47, 1, tap: true) == nil)
        #expect(g.sample(.sleeping, 80, 115, 2, tap: true) == nil)
        let times = [0.0, 0.16, 0.33, 0.61, 0.76, 0.92, 1.2]
        // The head centre is at 82.5 pt on her side. A tap at x=72 is on its left.
        for (x, expected) in [(72, [0, 1, 2, 2, 1, 0]), (97, [0, 4, 5, 5, 4, 0])] {
            var gesture = Gesture()
            let sequence = times.compactMap { gesture.sample(.sleeping, CGFloat(x), 75, $0, tap: $0 == 0) }
            #expect(sequence == expected)
            #expect(!gesture.pat.pettingSofa(at: 1.2))
        }
        let sequence = [0.0, 0.15, 0.27, 0.48, 0.6, 0.75, 0.94, 1.06, 1.22, 1.35].map {
            g.sample(.reclining, 55, 58, $0 + 3, tap: $0 == 0)
        }
        #expect(sequence == [0, 1, 2, 1, 3, 4, 5, 4, 0, nil])
    }

    @Test func strokesStayWithThePoseAndReturnThroughCentre() {
        var g = Gesture()
        #expect(g.sample(.sleeping, 60, 76, 0) == nil)
        #expect(g.sample(.sleeping, 105, 76, 0.11) == nil)
        #expect(g.sample(.sleeping, 60, 76, 0.23) == 0)
        let frames = [59, 59, 106, 106, 106, 106].enumerated().map { i, x in
            g.sample(.sleeping, CGFloat(x), 76, 0.33 + Double(i) / 10)
        }
        #expect(frames == [1, 2, 1, 0, 4, 5])
        #expect(g.sample(.sleeping, 106, 76, 1.15) == 4)
        #expect(g.sample(.sleeping, 106, 76, 1.26) == 0)
        #expect(g.sample(.sleeping, 106, 76, 1.55) == nil)
    }

    @Test func draggingWorkAndChangingPostureCancelTheGesture() {
        var g = Gesture()
        #expect(g.sample(.reclining, 65, 54, 0, tap: true) == 0)
        #expect(g.pat.pettingSofa(at: 0.1))
        #expect(g.sample(.reclining, 65, 54, 0.2, dragging: true) == nil)
        #expect(g.sample(.reclining, 65, 54, 0.3) == nil)
        #expect(!g.pat.pettingSofa(at: 0.31))
        #expect(g.sample(.reclining, 65, 54, 0.4, tap: true) == 0)
        #expect(g.sample(nil, 65, 54, 0.5, tap: true) == nil)
        #expect(g.sample(.sleeping, 78, 71, 0.6) == nil)
        #expect(g.sample(.sleeping, 78, 71, 0.7, tap: true) == 0)
        #expect(g.sample(.upright, 78, 56, 0.8) == nil)
        #expect(g.sample(.sleeping, 78, 71, 0.9, tap: true, activity: .running) == nil)
        #expect(g.sample(.sleeping, 78, 71, 1.0, tap: true, activity: .waiting) == nil)
    }

    @Test func reducedMotionShowsOneStillSmile() {
        for head in [PetPat.Head.reclining, .sleeping] {
            var g = Gesture()
            for i in 0..<10 {
                #expect(g.sample(head, 75, 63, Double(i)/10, tap: i == 0, reduced: true) == 0)
            }
            #expect(g.sample(head, 75, 63, 1.4, reduced: true) == nil)
        }
    }
}
