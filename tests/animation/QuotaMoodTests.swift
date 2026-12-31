import CoreGraphics
import Foundation
import Testing
@testable import NyaCompanion

struct QuotaMoodTests {
    let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func display(_ left: Double, resetIn: Double = 300, weeklyUsed: Double = 0) -> QuotaDisplay {
        let reading = QuotaReading(reported: now, reset: now.addingTimeInterval(resetIn), used: 100 - left,
                                   weeklyUsed: weeklyUsed, weeklyReset: now.addingTimeInterval(60_000))
        return QuotaDisplay(reading, at: now)
    }

    @Test func thresholdsUseRawFiveHourBalanceAndIgnoreTimeToReset() {
        let cases: [(Double, QuotaMood)] = [
            (100, .calm), (15.01, .calm), (15, .tense), (10.01, .tense),
            (10, .anxious), (5.01, .anxious), (5, .critical), (3, .critical),
            (1, .critical), (0.01, .critical), (0, .exhausted)
        ]
        for (left, expected) in cases {
            for seconds in [1.0, 12_000] {
                #expect(QuotaMood(display(left, resetIn: seconds, weeklyUsed: 99)) == expected)
            }
        }
        #expect(QuotaMood(display(80, weeklyUsed: 100)) == .exhausted)
        #expect(QuotaMood(nil) == .calm)
        #expect(QuotaMood(display(2, resetIn: 0)) == .calm)
    }

    @Test func glancesBlinkAndYieldToInteraction() {
        for (left, interval) in [(15.0, 14.0), (10, 6), (3, 4)] {
            let mood = QuotaMood(display(left))
            #expect(mood.look(at: 1, reduced: false) == .blink)
            #expect(mood.look(at: 1.3, reduced: false) == .ring)
            #expect(mood.look(at: 1.75, reduced: false) == .blink)
            #expect(mood.look(at: 2, reduced: false) == .none)
            #expect(mood.look(at: interval + 1.3, reduced: false) == .ring)
            let still = mood.look(at: 1.3, reduced: true)
            #expect(still == .none)
            let busy = mood.look(at: 1.3, reduced: false, distracted: true)
            #expect(busy == still)
        }
    }

    @Test func anxietyAddsASecondShortGlance() {
        #expect(QuotaMood.tense.look(at: 2.28, reduced: false) == .none)
        #expect(QuotaMood.anxious.look(at: 2.28, reduced: false) == .ring)
        #expect(QuotaMood.anxious.look(at: 2.50, reduced: false) == .none)
    }

    @Test func criticalReadingsContinueTheSameGlanceCycle() {
        var show = QuotaMood.Performance()
        show.update(display(5), at: 10)
        show.update(display(3), at: 11)
        #expect(show.look(at: 11.3, reduced: false) == .ring)
        show.update(display(1), at: 14)
        #expect(show.look(at: 15.3, reduced: false) == .ring)
        show.update(display(0), at: 15.4)
        #expect(show.look(at: 15.4, reduced: false) == .none)
        #expect(show.look(at: 16.7, reduced: false) == .none)
    }

    @Test func noEarlyRestAndRecoveryClearsTheSeat() {
        var sofa = Beanbag()
        for left in [15.0, 10, 5, 3, 1, 0.01] {
            sofa.update(display(left), at: 20 - left)
            for activity: Activity in [.idle, .running] {
                #expect(sofa.frame(at: 20 - left, activity: activity, reduced: false) == nil)
            }
        }
        sofa.update(display(0), at: 21)
        #expect(sofa.frame(at: 22, activity: .running, reduced: false) == nil)
        #expect(sofa.frame(at: 23, activity: .idle, reduced: false) == .pauseTyping)
        #expect(sofa.frame(at: 25, activity: .idle, reduced: false) == .resting)
        sofa.update(display(100), at: 26)
        #expect(sofa.frame(at: 29, activity: .running, reduced: false) == nil)
        #expect(QuotaMood(display(100)).look(at: 1.2, reduced: false) == .none)
    }

    private func raster(_ image: CGImage) throws -> Data {
        let c = try #require(CGContext(data: nil, width: 192, height: 208, bitsPerComponent: 8, bytesPerRow: 768,
                                       space: CGColorSpaceCreateDeviceRGB(),
                                       bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        c.draw(image, in: CGRect(x: 0, y: 0, width: 192, height: 208))
        return Data(bytes: c.data!, count: 768 * 208)
    }

    private func expectSamePixels(_ a: Data, _ b: Data, x: Range<Int>, y: Range<Int>) {
        for row in y {
            let start = (row * PetArt.width + x.lowerBound) * 4
            let span = start..<(start + x.count * 4)
            #expect(a[span] == b[span], "Row \(row), columns \(x)")
        }
    }

    @Test func closingKeepsHeadAndLaptopRegistered() throws {
        let res = try TestResources.builtIn.load()
        let typing = try raster(res.art[.running].frames[3])
        func pixels(_ f: Beanbag.Frame) throws -> Data {
            try raster(res.sofa.image(f, poses: res.poses))
        }
        let blink = try pixels(.pauseTyping)
        #expect(typing == blink)
        let closing = try pixels(.closing)
        let closed = try pixels(.closed)
        let jump = try pixels(.pushOff)
        let hop = try pixels(.hop)
        for image in [closing, closed] {
            #expect(image.prefix(148 * 768) == typing.prefix(148 * 768))
            // The jewel and bow, outside hair and flared right skirt stay put.
            expectSamePixels(image, typing, x: 81..<106, y: 148..<159)
            expectSamePixels(image, typing, x: 131..<169, y: 148..<201)
        }
        // Leaving the laptop behind uses exactly the same airborne character.
        #expect(jump.prefix(184 * 768) == hop.prefix(184 * 768))
        #expect(hop.dropFirst(184 * 768).allSatisfy { $0 == 0 })
        // The mark between the fingertips and the near edge stay in place.
        expectSamePixels(closed, jump, x: 76..<95, y: 186..<190)
        expectSamePixels(closed, jump, x: 60..<99, y: 190..<196)
        #expect(jump[190 * 768 + 60 * 4 + 3] == 255)
        #expect(closing != closed)
        #expect(hop != jump)
    }

    @Test func laptopBaseKeepsParallelEdgesThroughTakeoff() throws {
        let res = try TestResources.builtIn.load()
        let typing = try raster(res.art[.running].frames[3])
        let closing = try raster(res.sofa.image(.closing, poses: res.poses))
        let closed = try raster(res.sofa.image(.closed, poses: res.poses))
        let prop = try raster(res.sofa.image(.pushOff, poses: res.poses))
        func offset(_ x: Int, _ y: Int) -> Int { (y * PetArt.width + x) * 4 }
        func ink(_ image: Data, _ x: Int, _ y: Int) -> Bool {
            let pixel = offset(x, y)
            return image[pixel + 3] > 180 && image[pixel + 1] < 60
        }
        // Measure the original silhouette directly, including the sloping right side.
        // The two anti-aliased contours can round to adjacent rows.
        for x in 50...115 {
            let original = try #require((190...201).last { ink(typing, x, $0) })
            let bottom = try #require((190...201).last { ink(prop, x, $0) })
            #expect(abs(original - bottom) <= 1)
            for image in [closing, closed, prop] {
                #expect(ink(image, x, bottom - 5))
                #expect(!ink(image, x, bottom - 3))
                #expect(!ink(image, x, bottom - 2))
            }
            // Include the antialiasing under the bottom edge.
            for image in [closing, closed] {
                expectSamePixels(image, prop, x: x..<(x + 1), y: (bottom - 4)..<(bottom + 3))
            }
        }
        func alpha(_ x: Int, _ y: Int) -> UInt8 { prop[offset(x, y) + 3] }
        #expect(alpha(46, 196) > 200 && alpha(46, 199) < 60)
        #expect(alpha(119, 192) > 200 && alpha(119, 196) < 60)
    }

    @Test func restingCollarStaysRegisteredThroughKicksAndPats() throws {
        let res = try TestResources.builtIn.load()
        let still = try raster(res.sofa.image(.resting, poses: res.poses))
        for (row, frame) in Beanbag.Frame.patRows.enumerated() where frame != .asleep {
            let pats = res.sofa.pats[(row * 5)..<(row * 5 + 5)]
            for cel in [res.sofa.image(frame, poses: res.poses)] + pats {
                expectSamePixels(try raster(cel), still, x: 84..<113, y: 121..<127)
            }
        }
    }

    @Test func bothGlancesPreserveKeyboardAndHands() throws {
        let resources = TestResources.builtIn
        let typing = try raster(resources.load().art[.running].frames[0])
        let looks = try resources.loadQuotaLooks()
        #expect(looks.count == 2)
        for look in looks {
            let pixels = try raster(look)
            #expect(pixels.suffix(59 * 768) == typing.suffix(59 * 768))
            #expect(pixels != typing)
        }
    }
}
