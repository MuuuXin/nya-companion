import CoreGraphics
import Foundation

/// All coordinates are in desktop points, with the desk's bottom left at (0, 0).
enum HelperArt {
    struct Response {
        let lean: PetPose.Lean
        let nod: CGFloat

        func image(in poses: PetPoseAtlas) -> CGImage {
            lean == .center ? poses.work[0] : poses.puzzled[lean.rawValue - 1]
        }
    }

    static func response(_ greeting: Helpers.Greeting?, onRight: Bool) -> Response? {
        guard let greeting else { return nil }
        let accent = greeting.beat == 1
        if greeting.outcome == .success {
            return Response(lean: .center, nod: accent ? 4 : 0)
        }
        let lean: PetPose.Lean = onRight ? (accent ? .right : .slightRight) : (accent ? .left : .slightLeft)
        return Response(lean: lean, nod: 0)
    }

    // Lower the head and shoulders, keeping the keyboard and the desk registered.
    static func drawPet(_ image: CGImage, nod: CGFloat, in c: CGContext) {
        let rect = CGRect(origin: .zero, size: DesktopFrames.petSize)
        guard nod > 0 else { c.draw(image, in: rect); return }
        c.saveGState()
        c.clip(to: CGRect(x: 0, y: 0, width: rect.width, height: 33))
        c.draw(image, in: rect)
        c.restoreGState()
        c.saveGState()
        c.clip(to: CGRect(x: 0, y: 33, width: rect.width, height: rect.height - 33))
        c.translateBy(x: 0, y: 33)
        c.scaleBy(x: 1, y: 1 - nod / 66)
        c.translateBy(x: 0, y: -33)
        c.draw(image, in: rect)
        c.restoreGState()
    }

    private static func cue(_ c: CGContext, outcome: Helpers.Pose, right: Bool) {
        let ink = CGColor(red: 0.18, green: 0.13, blue: 0.23, alpha: 1)
        let shadow = CGColor(red: 0.825, green: 0.77, blue: 0.895, alpha: 1)
        c.saveGState()
        c.translateBy(x: right ? 125 : 7, y: 100)
        if outcome == .success {
            for (x, y, r) in [(0.0, 0.0, 8.5), (right ? 10.0 : -10.0, 9.0, 4.5)] {
                c.saveGState()
                c.translateBy(x: x, y: y)
                c.setFillColor(CGColor(red: 1, green: 0.83, blue: 0.38, alpha: 1))
                c.setStrokeColor(ink)
                c.setLineWidth(1.3)
                c.move(to: CGPoint(x: 0, y: r))
                for i in 1...4 {
                    let a = CGFloat(i) * .pi / 2
                    c.addQuadCurve(to: CGPoint(x: sin(a) * r * 0.74, y: cos(a) * r), control: .zero)
                }
                c.closePath()
                c.drawPath(using: .fillStroke)
                c.restoreGState()
            }
        } else {
            c.rotate(by: right ? -0.17 : 0.17)
            c.setLineCap(.round)
            for width in [5.8, 2.7] {
                c.setStrokeColor(width > 3 ? ink : shadow)
                c.setLineWidth(width)
                c.move(to: CGPoint(x: -5, y: 5))
                c.addCurve(to: CGPoint(x: 5, y: 5), control1: CGPoint(x: -4, y: 11), control2: CGPoint(x: 5, y: 11))
                c.addCurve(to: CGPoint(x: 0, y: -3), control1: CGPoint(x: 5, y: 1), control2: CGPoint(x: 0, y: 1))
                c.move(to: CGPoint(x: 0, y: -9))
                c.addLine(to: CGPoint(x: 0, y: -8.9))
                c.strokePath()
            }
        }
        c.restoreGState()
    }

    static func draw(_ item: Helpers.Drawing, image: CGImage, onRight: Bool, desk: Bool, in c: CGContext) {
        c.saveGState()
        defer { c.restoreGState() }
        c.translateBy(x: onRight ? 0 : Helpers.edge, y: 0)
        var rect = item.rect.offsetBy(dx: -Helpers.edge, dy: 0)
        if onRight { rect.origin.x = DesktopFrames.petSize.width - rect.maxX }
        c.setAlpha(item.opacity)
        c.draw(image, in: rect)
        if desk, let greeting = item.greeting {
            cue(c, outcome: greeting.outcome, right: onRight)
        }
    }
}
