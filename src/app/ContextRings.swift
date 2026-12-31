import AppKit

struct RingLayout: Equatable {
    let frame: CGRect
    let circles: [CGRect]

    init(count: Int, pet: CGRect, screen: CGRect, compact: Bool = false) {
        let area = screen.insetBy(dx: 5, dy: 5)
        guard count > 0 else {
            frame = CGRect(x: pet.midX, y: pet.maxY, width: 0, height: 0)
            circles = []
            return
        }
        let above = area.maxY - pet.maxY
        let below = pet.minY - area.minY
        let maxHeight = max(above, below)
        var columns = min(count, 4)
        while columns * 44 < Int(area.width) - 44 && columns < count &&
            CGFloat((count + columns - 1) / columns) * 44 > maxHeight { columns += 1 }
        let rows = (count + columns - 1) / columns
        let fullPitch = min(44, floor(area.width / CGFloat(columns)), floor(maxHeight / CGFloat(rows)))
        let pitch = compact ? min(26, fullPitch) : fullPitch
        let size = CGSize(width: pitch * CGFloat(columns), height: pitch * CGFloat(rows))
        let x = min(max(round(pet.midX - size.width / 2), area.minX), area.maxX - size.width)
        // Use the same side at both sizes so expanding never moves away from the pointer.
        let y = above >= fullPitch * CGFloat(rows) ? pet.maxY : pet.minY - size.height
        frame = CGRect(origin: CGPoint(x: x, y: y), size: size)
        circles = (0..<count).map { index in
            let row = index / columns
            let inRow = min(columns, count - row * columns)
            let left = CGFloat(columns - inRow) * pitch / 2
            return CGRect(x: left + CGFloat(index % columns) * pitch, y: CGFloat(row) * pitch,
                          width: pitch, height: pitch).insetBy(dx: 2, dy: 2)
        }
    }

    func circles(in window: CGRect) -> [CGRect] {
        circles.map { $0.offsetBy(dx: frame.minX - window.minX, dy: frame.minY - window.minY) }
    }

    // A small spatial margin absorbs hand jitter without a delay on exit.
    func isNear(_ point: CGPoint, active: Bool) -> Bool {
        let margin: CGFloat = active ? 6 : 4
        return !circles.isEmpty && frame.insetBy(dx: -margin, dy: -margin).contains(point)
    }

    func hit(_ point: CGPoint) -> Int? {
        let p = CGPoint(x: point.x - frame.minX, y: point.y - frame.minY)
        return circles.firstIndex { hypot($0.midX - p.x, $0.midY - p.y) <= $0.width / 2 }
    }

    func tooltip(index: Int?, size: CGSize, screen: CGRect) -> CGRect {
        let area = screen.insetBy(dx: 5, dy: 5)
        let center = index.map { frame.minX + circles[$0].midX } ?? frame.midX
        let x = min(max((center - size.width / 2).rounded(), area.minX), area.maxX - size.width)
        let y = frame.maxY + 4 + size.height <= area.maxY ? frame.maxY + 4 : frame.minY - 4 - size.height
        return CGRect(x: x, y: max(y, area.minY), width: size.width, height: size.height)
    }
}

private func glass(_ content: NSView, radius: CGFloat) -> NSView {
    content.autoresizingMask = [.width, .height]
    if #available(macOS 26.0, *) {
        let effect = NSGlassEffectView(frame: content.frame)
        effect.appearance = NSAppearance(named: .darkAqua)
        effect.cornerRadius = radius
        effect.contentView = content
        return effect
    }
    content.wantsLayer = true
    content.layer?.backgroundColor = NSColor(white: 0.12, alpha: 0.78).cgColor
    content.layer?.cornerRadius = radius
    return content
}

private final class Dial: NSView {
    var row: QuotaDisplay? { didSet { if row != oldValue { needsDisplay = true } } }
    var expansion: CGFloat = 0 { didSet { if oldValue != expansion { needsDisplay = true } } }
    var highlighted = false { didSet { if oldValue != highlighted { needsDisplay = true } } }

    override func draw(_ dirtyRect: NSRect) {
        guard let row else { return }
        let center = CGPoint(x: bounds.midX, y: bounds.midY)
        let inset = 2.7 + 0.8 * expansion
        let width = 1.8 + 0.7 * expansion
        let ellipse = bounds.insetBy(dx: inset, dy: inset)
        let track = NSBezierPath(ovalIn: ellipse)
        track.lineWidth = width
        NSColor(white: 1, alpha: highlighted ? 0.22 + 0.2 * expansion : 0.22).setStroke()
        track.stroke()
        if let progress = row.usage?.fraction, progress > 0,
           let context = NSGraphicsContext.current?.cgContext {
            // Transform the path only. The stroke width and text stay constant.
            let axes = CGAffineTransform(translationX: center.x, y: center.y)
                .scaledBy(x: ellipse.width / 2, y: ellipse.height / 2)
            let arc = CGMutablePath()
            arc.addArc(center: .zero, radius: 1, startAngle: .pi / 2,
                       endAngle: .pi / 2 - 2 * .pi * progress, clockwise: true, transform: axes)
            context.saveGState()
            context.setLineCap(.round)
            context.setLineWidth(width)
            context.setStrokeColor(CGColor(gray: 1, alpha: 0.94))
            context.addPath(arc)
            context.strokePath()
            context.restoreGState()
        }
        // Reveal the percentage once the expanded dial has room for it.
        let fade = min(1, max(0, (expansion - 0.50) / 0.48))
        let opacity = fade * fade * (3 - 2 * fade)
        if opacity > 0 && bounds.width >= 30 {
            let label = (row.dial) as NSString
            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.monospacedDigitSystemFont(ofSize: label.length > 3 ? 10 : 11, weight: .semibold),
                .foregroundColor: NSColor(white: 1, alpha: opacity)
            ]
            let size = label.size(withAttributes: attrs)
            label.draw(at: CGPoint(x: center.x - size.width / 2, y: center.y - size.height / 2),
                       withAttributes: attrs)
        }
    }
}

final class RingView: NSView {
    private var dials: [Dial] = []
    var rows: [QuotaDisplay] = [] { didSet {
        for (dial, row) in zip(dials, rows) { dial.row = row }
    } }
    var hover: Int? { didSet {
        guard oldValue != hover else { return }
        if let oldValue, dials.indices.contains(oldValue) { dials[oldValue].highlighted = false }
        if let hover, dials.indices.contains(hover) { dials[hover].highlighted = true }
    } }

    private var small: [CGRect] = []
    private var large: [CGRect] = []
    private var motion = RingMotion()
    private var stopLink: (() -> Void)?
    var animating: Bool { motion.moving }
    var expanded: Bool { motion.target == 1 }

    func arrange(small: [CGRect], large: [CGRect]) {
        guard self.small != small || self.large != large else { return }
        self.small = small
        self.large = large
        if dials.count != large.count {
            hover = nil
            for surface in subviews { surface.removeFromSuperview() }
            dials = zip(large, rows).map { rect, row in
                let dial = Dial(frame: CGRect(origin: .zero, size: rect.size))
                dial.row = row
                addSubview(glass(dial, radius: rect.width / 2))
                return dial
            }
        }
        render()
    }

    func transition(expanded: Bool, reduced: Bool) {
        if motion.target != (expanded ? 1 : 0) || (reduced && animating) {
            motion.aim(expanded: expanded, at: CACurrentMediaTime(), reduced: reduced)
            render()
        }
        guard animating else { return }
        if #available(macOS 14, *) {
            if stopLink == nil {
                let link = displayLink(target: self, selector: #selector(step))
                stopLink = { link.invalidate() }
                link.add(to: .main, forMode: .common)
            }
        } else {
            step() // Use the pet's existing timer on macOS 13.
        }
    }

    @objc private func step() {
        motion.advance(to: CACurrentMediaTime())
        render()
    }

    private func render() {
        if !animating {
            stopLink?()
            stopLink = nil
        }
        let t = min(1, max(0, motion.value))
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0
            context.allowsImplicitAnimation = false
            for (i, dial) in dials.enumerated() {
                let rect = motion.frame(from: small[i], to: large[i])
                let surface = subviews[i]
                if surface.frame.size != rect.size { dial.needsDisplay = true }
                surface.frame = rect
                if #available(macOS 26, *), let effect = surface as? NSGlassEffectView {
                    effect.cornerRadius = min(rect.width, rect.height) / 2
                } else {
                    surface.layer?.cornerRadius = min(rect.width, rect.height) / 2
                }
                dial.expansion = t
            }
        }
    }
}

private final class RingTip: NSView {
    private let name = NSTextField(wrappingLabelWithString: "")
    private let stats = NSTextField(labelWithString: "")

    override init(frame: NSRect) {
        super.init(frame: frame)
        name.font = .systemFont(ofSize: 13, weight: .semibold)
        name.textColor = .white
        stats.font = .monospacedDigitSystemFont(ofSize: 11.5, weight: .medium)
        stats.textColor = NSColor(white: 0.88, alpha: 1)
        addSubview(name)
        addSubview(stats)
    }
    required init?(coder: NSCoder) { fatalError() }

    func configure(title: String, detail: String?, maxWidth: CGFloat) -> CGSize {
        name.stringValue = title
        name.maximumNumberOfLines = detail == nil ? 1 : 5
        name.lineBreakMode = detail == nil ? .byTruncatingTail : .byCharWrapping
        stats.isHidden = detail == nil
        stats.stringValue = detail ?? ""
        let width = min(maxWidth - 24, max(ceil(stats.intrinsicContentSize.width) + 2,
            ceil((title as NSString).size(withAttributes: [.font: name.font!]).width) + 4))
        let height = ceil(name.cell!.cellSize(forBounds: CGRect(x: 0, y: 0, width: width, height: 120)).height)
        name.frame = CGRect(x: 12, y: detail == nil ? 7 : 28, width: width, height: min(height, 92))
        stats.frame = CGRect(x: 12, y: 8, width: width, height: 16)
        return CGSize(width: width + 24, height: name.frame.maxY + (detail == nil ? 7 : 9))
    }
}

final class QuotaRing {
    private let view = RingView()
    private let tip = RingTip(frame: .zero)
    private lazy var rings = makeWindow(view)
    private lazy var bubble = makeWindow(glass(tip, radius: 14))
    private var lastTip: (title: String, detail: String?)?
    private var hoverSince: TimeInterval = 0
    private var layout: RingLayout?
    private var compactLayout: RingLayout?
    private var petFrame = NSRect.zero
    private var visibleFrame = NSRect.zero
    var notice = PetNotice()
    var onInspect: ((Bool) -> Void)?
    var abovePet: Bool { (layout?.frame.minY ?? petFrame.maxY) >= petFrame.maxY }

    private func makeWindow(_ content: NSView) -> NSPanel {
        let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.ignoresMouseEvents = true
        panel.level = .floating
        panel.collectionBehavior = PetBehavior.overlayBehavior
        panel.contentView = content
        return panel
    }

    func update(_ display: QuotaDisplay?) {
        let rows = display.map { [$0] } ?? []
        if view.rows.count != rows.count {
            layout = nil
            view.hover = nil
        }
        view.rows = rows
        if rows.isEmpty {
            hide()
            view.arrange(small: [], large: [])
        }
    }

    func hide() {
        if rings.isVisible { rings.orderOut(nil) }
        if bubble.isVisible { bubble.orderOut(nil) }
        view.hover = nil
        if view.expanded { onInspect?(false) }
        view.transition(expanded: false, reduced: true)
        layout = nil
        compactLayout = nil
    }

    func follow(_ pet: NSPanel, dragging: Bool = false,
                mouse: CGPoint = NSEvent.mouseLocation, now: TimeInterval = ProcessInfo.processInfo.systemUptime) {
        let message = notice.message(at: now)
        guard !view.rows.isEmpty || message != nil else {
            if lastTip != nil && bubble.isVisible { bubble.orderOut(nil) }
            return
        }
        guard pet.isVisible, let screen = pet.screen?.visibleFrame else { hide(); return }
        if layout == nil || petFrame != pet.frame || visibleFrame != screen {
            petFrame = pet.frame
            visibleFrame = screen
            // Keep a stable transparent window. Only the glass discs move and resize.
            let full = RingLayout(count: view.rows.count, pet: petFrame, screen: screen)
            let small = RingLayout(count: view.rows.count, pet: petFrame, screen: screen, compact: true)
            if !view.rows.isEmpty {
                if rings.frame != full.frame { rings.setFrame(full.frame, display: false) }
                view.arrange(small: small.circles(in: full.frame), large: full.circles)
            }
            layout = full
            compactLayout = small
        }
        guard let full = layout, let small = compactLayout else { return }
        if !view.rows.isEmpty && !rings.isVisible { rings.orderFrontRegardless() }
        let active = view.expanded || view.animating
        let expand = !dragging && (active ? full : small).isNear(mouse, active: active)
        if expand != view.expanded { onInspect?(expand) }
        view.transition(expanded: expand, reduced: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
        let layout = expand ? full : small
        let index = expand ? layout.hit(mouse) : nil
        if view.hover != index { view.hover = index; hoverSince = now }
        let title: String
        let detail: String?
        if let index, now - hoverSince >= 0.25 {
            title = view.rows[index].title
            detail = view.rows[index].detail
        } else if let message {
            title = message
            detail = nil
        } else {
            if bubble.isVisible { bubble.orderOut(nil) }
            return
        }
        if lastTip?.title != title || lastTip?.detail != detail {
            let size = tip.configure(title: title, detail: detail, maxWidth: min(320, screen.width - 10))
            bubble.setContentSize(size)
            lastTip = (title, detail)
        }
        var rect = layout.tooltip(index: detail == nil ? nil : index, size: bubble.frame.size, screen: screen)
        if rect.intersects(pet.frame) {
            rect.origin.y = layout.frame.minY >= pet.frame.maxY
                ? pet.frame.minY - rect.height - 4 : pet.frame.maxY + 4
        }
        rect.origin.y = min(max(rect.minY, screen.minY + 5), screen.maxY - rect.height - 5)
        if bubble.frame != rect { bubble.setFrame(rect, display: true) }
        if !bubble.isVisible { bubble.orderFrontRegardless() }
    }
}
