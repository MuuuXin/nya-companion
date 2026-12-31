import AppKit

private final class HelperView: NSView {
    var images: [CGImage] = []
    var drawings: [Helpers.Drawing] = [] {
        didSet { if oldValue != drawings { needsDisplay = true } }
    }
    var onRight = false {
        didSet { if oldValue != onRight { needsDisplay = true } }
    }
    var desk = false {
        didSet { if oldValue != desk { needsDisplay = true } }
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        context.clear(bounds)
        context.interpolationQuality = .high
        for item in drawings {
            var rect = item.rect
            if onRight { rect.origin.x = bounds.width - rect.maxX }
            HelperArt.draw(item, image: images[item.frame(onRight: onRight)], onRight: onRight,
                           desk: desk, in: context)
            if item.extra > 0 {
                let label = "+\(item.extra)" as NSString
                let style: [NSAttributedString.Key: Any] = [
                    .font: NSFont.boldSystemFont(ofSize: 11), .foregroundColor: NSColor.white
                ]
                let size = label.size(withAttributes: style)
                let badge = CGRect(x: rect.maxX - size.width - 7, y: rect.maxY - 20,
                                   width: size.width + 8, height: size.height + 2)
                NSColor(calibratedRed: 0.29, green: 0.22, blue: 0.41, alpha: 1).setFill()
                NSBezierPath(roundedRect: badge, xRadius: 7, yRadius: 7).fill()
                label.draw(at: CGPoint(x: badge.minX + 4, y: badge.minY + 1), withAttributes: style)
            }
        }
    }
}

final class HelperPanel {
    private let view = HelperView(frame: CGRect(origin: .zero, size: Helpers.size))
    private let panel: NSPanel
    var helpers = Helpers()
    private var greeting: Helpers.Greeting? { view.desk ? view.drawings.compactMap(\.greeting).first : nil }
    var response: HelperArt.Response? { HelperArt.response(greeting, onRight: view.onRight) }

    init(images: [CGImage]) {
        view.images = images.map { DesktopFrames.sample($0, at: DesktopFrames.helperSize) }
        panel = NSPanel(contentRect: view.frame, styleMask: [.borderless, .nonactivatingPanel],
                        backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.ignoresMouseEvents = true
        panel.level = .floating
        panel.collectionBehavior = PetBehavior.overlayBehavior
        panel.contentView = view
    }

    func hide() {
        panel.parent?.removeChildWindow(panel)
        if panel.isVisible { panel.orderOut(nil) }
    }

    func follow(_ pet: NSPanel, at now: Double, reduced: Bool, enabled: Bool, desk: Bool) {
        let sprites = enabled ? helpers.drawings(at: now, reduced: reduced) : []
        guard !sprites.isEmpty, let screen = pet.screen?.visibleFrame else {
            view.drawings = []
            if panel.parent != nil { hide() }
            return
        }
        let layout = Helpers.layout(pet: pet.frame, screen: screen)
        if panel.frame.origin != layout.frame.origin { panel.setFrameOrigin(layout.frame.origin) }
        view.onRight = layout.onRight
        view.desk = desk
        view.drawings = sprites
        if panel.parent == nil { pet.addChildWindow(panel, ordered: .below) }
    }
}
