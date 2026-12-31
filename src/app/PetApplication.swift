import AppKit
import UniformTypeIdentifiers

private let codexBundleID = "com.openai.codex"

func runningCodexDesktop() -> NSRunningApplication? {
    NSRunningApplication.runningApplications(withBundleIdentifier: codexBundleID)
        .max { ($0.launchDate ?? .distantPast) < ($1.launchDate ?? .distantPast) }
}

private final class PetPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

private final class PetView: NSView {
    override var mouseDownCanMoveWindow: Bool { false }
    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    var drag: PetDrag?
    var gaze = PetGaze()
    var pendingTap: CGPoint?
    // Cache only the high-resolution running and typing-pat frames.
    private var sampled: [ObjectIdentifier: CGImage] = [:]

    func resetSamples() { sampled.removeAll() }

    private func desktopImage(_ image: CGImage) -> CGImage {
        guard image.width > PetArt.width else { return image }
        let key = ObjectIdentifier(image)
        if let cached = sampled[key] { return cached }
        let result = DesktopFrames.sample(image, at: DesktopFrames.petSize)
        sampled[key] = result
        return result
    }

    var frameImage: CGImage? {
        didSet {
            if frameImage !== oldValue { needsDisplay = true }
        }
    }
    var coffeeImage: CGImage? {
        didSet {
            if coffeeImage !== oldValue { needsDisplay = true }
        }
    }
    var nod: CGFloat = 0 {
        didSet { if nod != oldValue { needsDisplay = true } }
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        context.clear(bounds)
        guard let frameImage else { return }
        NSGraphicsContext.current?.imageInterpolation = .high
        func drawImage(_ cgImage: CGImage) {
            let image = NSImage(cgImage: cgImage, size: bounds.size)
            image.draw(in: bounds, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        }
        if nod > 0 {
            context.saveGState()
            context.translateBy(x: 0, y: bounds.height)
            context.scaleBy(x: 1, y: -1)
            HelperArt.drawPet(desktopImage(frameImage), nod: nod, in: context)
            context.restoreGState()
        } else {
            drawImage(desktopImage(frameImage))
        }
        if let coffeeImage { drawImage(coffeeImage) }
    }

    override func mouseDown(with event: NSEvent) {
        guard let window else { return }
        gaze = PetGaze()
        pendingTap = nil
        drag = PetDrag(mouse: window.convertPoint(toScreen: event.locationInWindow), origin: window.frame.origin)
    }

    override func mouseDragged(with event: NSEvent) {
        guard let window else { return }
        let mouse = window.convertPoint(toScreen: event.locationInWindow)
        if let origin = drag?.move(to: mouse, at: ProcessInfo.processInfo.systemUptime) {
            window.setFrameOrigin(origin)
        }
    }

    override func mouseUp(with event: NSEvent) {
        if drag?.hasMoved == true {
            gaze = PetGaze(releasedAt: ProcessInfo.processInfo.systemUptime)
        } else if drag != nil {
            pendingTap = convert(event.locationInWindow, from: nil)
        }
        drag = nil
    }
}

final class PetApplication: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private let preferences = UserDefaults.standard
    private let monitorQueue = DispatchQueue(label: "local.nya-companion.art-loading", qos: .userInitiated)
    private let quotaRing = QuotaRing()
    private let spriteView = PetView()
    private var panel: PetPanel?
    private var helperPanel: HelperPanel?
    private var statusItem: NSStatusItem?
    private var toggleItem: NSMenuItem?
    private var timer: Timer?
    private var workspaceObservers: [NSObjectProtocol] = []
    private var monitor: RolloutMonitor?
    private var art: PetArtSlot?
    private var presentation = Presentation(activity: .idle, revision: 0)
    private var presentationStart = ProcessInfo.processInfo.systemUptime
    private var endedRevision: UInt64?
    private var loadID = UUID()
    private var previousCodexLaunchDate: Date?
    private var behavior = PetBehavior()
    private var pat = PetPat()
    private var patEnabled = true
    private var night = false
    private var usingBundledArt = true
    private var beanbag = Beanbag()
    private var deskLooks: [CGImage] = []
    private var quotaMood = QuotaMood.Performance()
    private var sofa: BeanbagAtlas?
    private var poses: PetPoseAtlas?
    private var sleepStart: TimeInterval?
    private var userHidden = false
    private var nextProcessCheck: TimeInterval = 0

    private let resources = PetResources.bundled
    private var timingURL: URL {
        let path = CompanionPaths.support.appendingPathComponent("animations.json")
        return FileManager.default.fileExists(atPath: path.path) ? path : resources.timing
    }
    private var selectedAtlas: URL {
        preferences.string(forKey: "atlasPath").map { URL(fileURLWithPath: $0) } ?? resources.atlas
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard FileManager.default.fileExists(atPath: resources.atlas.path) else {
            showError("请从构建后的 NyaCompanion.app 启动。")
            NSApp.terminate(nil)
            return
        }
        do {
            let builtIn = try resources.load()
            deskLooks = try resources.loadQuotaLooks()
            helperPanel = HelperPanel(images: try resources.loadHelpers())
            sofa = builtIn.sofa
            poses = builtIn.poses
            art = PetArtSlot(builtIn.art)
        } catch {
            showError(error.localizedDescription)
            NSApp.terminate(nil)
            return
        }

        patEnabled = !preferences.bool(forKey: "disableHeadPats")
        makeMenu()
        userHidden = preferences.bool(forKey: "hidden")
        makePanel()
        tick()
        updateMenuTitle()
        if selectedAtlas != resources.atlas || timingURL != resources.timing {
            reload(atlas: selectedAtlas, remember: false, presentErrors: false)
        }
        let client = AccountQuota.bundled(in: runningCodexDesktop()?.bundleURL ??
            NSWorkspace.shared.urlForApplication(withBundleIdentifier: codexBundleID))
        let monitor = RolloutMonitor(sessions: CompanionPaths.codexHome.appendingPathComponent("sessions"),
                                     inbox: ApprovalInbox(directory: CompanionPaths.approvalInbox),
                                     readAccount: client.map { $0.read(requested:) },
                                     quota: { [weak self] display in
            DispatchQueue.main.async {
                guard let self else { return }
                let now = ProcessInfo.processInfo.systemUptime
                self.quotaRing.update(display)
                self.beanbag.update(display, at: now)
                self.quotaMood.update(display, at: now)
            }
        }, helpers: { [weak self] update in
            DispatchQueue.main.async {
                self?.helperPanel?.helpers.update(update, at: ProcessInfo.processInfo.systemUptime)
            }
        }, completed: { [weak self] title in
            DispatchQueue.main.async {
                guard let self, self.panel?.isVisible == true else { return }
                self.quotaRing.notice.completed(title, at: ProcessInfo.processInfo.systemUptime)
            }
        }) {
            [weak self] next in
            DispatchQueue.main.async { self?.show(next) }
        }
        self.monitor = monitor
        quotaRing.onInspect = { [weak monitor] in monitor?.inspectingQuota($0) }
        let desktop = runningCodexDesktop()
        let launch = desktop?.launchDate
        previousCodexLaunchDate = launch
        monitor.start(desktopLaunchedAt: launch, pid: desktop?.processIdentifier)

        let workspace = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification,
                     NSWorkspace.didWakeNotification, NSWorkspace.activeSpaceDidChangeNotification,
                     NSWorkspace.didActivateApplicationNotification] {
            workspaceObservers.append(workspace.addObserver(forName: name, object: nil, queue: .main) {
                [weak self] note in
                if note.name == NSWorkspace.activeSpaceDidChangeNotification ||
                    note.name == NSWorkspace.didActivateApplicationNotification ||
                    note.name == NSWorkspace.didWakeNotification {
                    self?.refreshVisibility()
                }
                if let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                   app.bundleIdentifier != codexBundleID { return }
                self?.checkDesktop()
            })
        }
        let timer = Timer(timeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func applicationWillTerminate(_ notification: Notification) {
        timer?.invalidate()
        monitor?.stop()
        for token in workspaceObservers { NSWorkspace.shared.notificationCenter.removeObserver(token) }
    }

    private func makePanel() {
        let size = DesktopFrames.petSize
        let screen = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 800, height: 600)
        let fallback = NSPoint(x: screen.maxX - size.width - 28, y: screen.minY + 38)
        let saved = preferences.string(forKey: "windowOrigin").map(NSPointFromString)
        let origin = saved.flatMap { point in
            NSScreen.screens.contains { $0.visibleFrame.insetBy(dx: 20, dy: 20)
                .contains(NSPoint(x: point.x + size.width / 2, y: point.y + size.height / 2)) } ? point : nil
        } ?? fallback
        let panel = PetPanel(contentRect: NSRect(origin: origin, size: size),
                             styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        panel.level = .floating
        panel.collectionBehavior = PetBehavior.overlayBehavior
        panel.contentView = spriteView
        panel.delegate = self
        self.panel = panel
    }

    private func makeMenu() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let icon = NSImage(systemSymbolName: "pawprint.fill", accessibilityDescription: "NyaCompanion") {
            icon.isTemplate = true
            item.button?.image = icon
        } else {
            item.button?.title = "Nya"
        }
        item.button?.toolTip = "NyaCompanion"
        let menu = NSMenu()
        toggleItem = addItem("隐藏 NyaCompanion", action: #selector(togglePet), to: menu)
        menu.addItem(.separator())
        let patItem = addItem("摸头互动", action: #selector(togglePats(_:)), to: menu)
        patItem.state = patEnabled ? .on : .off
        patItem.toolTip = "轻点头顶，或在头顶左右来回移动鼠标"
        menu.addItem(.separator())
        addItem("更换图集…", action: #selector(chooseAtlas), to: menu)
        addItem("重新加载素材", action: #selector(reloadArt), to: menu)
        addItem("恢复内置图集", action: #selector(resetAtlas), to: menu)
        menu.addItem(.separator())
        addItem("退出 NyaCompanion", action: #selector(quit), to: menu)
        item.menu = menu
        statusItem = item
    }

    @discardableResult
    private func addItem(_ title: String, action: Selector, to menu: NSMenu) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        menu.addItem(item)
        return item
    }

    private func updateMenuTitle() {
        toggleItem?.title = userHidden ? "显示 NyaCompanion" : "隐藏 NyaCompanion"
    }

    func windowDidMove(_ notification: Notification) {
        guard let panel else { return }
        // Keep the rings with the pet between animation ticks during a drag.
        quotaRing.follow(panel, dragging: spriteView.drag != nil)
        preferences.set(NSStringFromPoint(panel.frame.origin), forKey: "windowOrigin")
    }

    @objc private func togglePats(_ sender: NSMenuItem) {
        patEnabled.toggle()
        preferences.set(!patEnabled, forKey: "disableHeadPats")
        sender.state = patEnabled ? .on : .off
        tick()
    }

    @objc private func togglePet() {
        userHidden.toggle()
        preferences.set(userHidden, forKey: "hidden")
        updateMenuTitle()
        refreshVisibility()
        tick()
    }

    private func refreshVisibility() {
        guard let panel else { return }
        let showPet = !userHidden
        guard panel.isVisible != showPet else { return }
        if !showPet {
            spriteView.drag = nil
            spriteView.pendingTap = nil
            sleepStart = nil
            pat = PetPat()
            spriteView.gaze = PetGaze()
            helperPanel?.hide()
            quotaRing.hide()
            quotaRing.notice = PetNotice()
            panel.orderOut(nil)
        } else {
            behavior = PetBehavior()
            quotaRing.notice.waiting(presentation.activity == .waiting, at: ProcessInfo.processInfo.systemUptime)
            panel.orderFrontRegardless()
        }
    }

    @objc private func chooseAtlas() {
        let picker = NSOpenPanel()
        picker.title = "更换 NyaCompanion图集"
        picker.allowedContentTypes = [.png, .webP]
        picker.allowsMultipleSelection = false
        NSApp.activate(ignoringOtherApps: true)
        picker.begin { [weak self] reply in
            guard reply == .OK, let atlas = picker.url else { return }
            self?.reload(atlas: atlas, remember: true)
        }
    }

    @objc private func reloadArt() { reload(atlas: selectedAtlas, remember: false) }
    @objc private func resetAtlas() { reload(atlas: resources.atlas, remember: true) }
    @objc private func quit() { NSApp.terminate(nil) }

    private func reload(atlas: URL, remember: Bool, presentErrors: Bool = true) {
        guard var candidate = art else { return }
        let id = UUID()
        loadID = id
        let timing = timingURL
        let dragAtlas = atlas == resources.atlas ? resources.run : nil
        monitorQueue.async { [weak self] in
            do {
                try candidate.reload(atlas: atlas, timing: timing, dragAtlas: dragAtlas)
                let loaded = candidate
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.loadID == id else { return }
                    self.art = loaded
                    self.spriteView.resetSamples()
                    self.usingBundledArt = atlas == self.resources.atlas
                    self.spriteView.gaze = PetGaze()
                    if remember {
                        if atlas == self.resources.atlas {
                            self.preferences.removeObject(forKey: "atlasPath")
                        } else {
                            self.preferences.set(atlas.path, forKey: "atlasPath")
                        }
                    }
                    self.tick()
                }
            } catch {
                DispatchQueue.main.async { [weak self] in
                    guard self?.loadID == id, presentErrors else { return }
                    self?.showError(error.localizedDescription)
                }
            }
        }
    }

    private func showError(_ message: String) {
        let alert = NSAlert()
        alert.messageText = "无法加载 NyaCompanion素材"
        alert.informativeText = message
        alert.addButton(withTitle: "好")
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }

    private func checkDesktop() {
        let desktop = runningCodexDesktop()
        let launch = desktop?.launchDate
        guard previousCodexLaunchDate != launch else { return }
        previousCodexLaunchDate = launch
        monitor?.desktopChanged(launchedAt: launch, pid: desktop?.processIdentifier)
    }

    private func show(_ next: Presentation) {
        presentation = next
        spriteView.gaze = PetGaze()
        presentationStart = ProcessInfo.processInfo.systemUptime
        quotaRing.notice.waiting(next.activity == .waiting, at: presentationStart)
        endedRevision = nil
        statusItem?.button?.toolTip = "NyaCompanion · " + statusLabel(next.activity)
        tick()
    }

    private func statusLabel(_ activity: Activity) -> String {
        switch activity {
        case .idle: return "待机"
        case .running: return "工作中"
        case .waiting: return "Codex 等待审批"
        case .jumping: return "Codex 已完成"
        case .failed: return "Codex 遇到错误"
        }
    }

    private func tick() {
        let now = ProcessInfo.processInfo.systemUptime
        if now >= nextProcessCheck {
            nextProcessCheck = now + 0.65
            night = PetBehavior.isNight(hour: Calendar.current.component(.hour, from: Date()))
            refreshVisibility()
            checkDesktop()
        }
        guard let art = art?.art else { return }
        let animation = art[presentation.activity]
        let elapsed = now - presentationStart
        let position = animation.timing.frame(at: elapsed)
        if position == nil,
           (presentation.activity == .jumping || presentation.activity == .failed),
           endedRevision != presentation.revision {
            endedRevision = presentation.revision
            monitor?.endReaction(presentation.revision)
        }
        guard let panel, panel.isVisible else { return }
        let mouse = NSEvent.mouseLocation
        quotaRing.follow(panel, dragging: spriteView.drag != nil, mouse: mouse, now: now)
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let idle = presentation.activity == .idle && spriteView.drag == nil
        let localMouse = CGPoint(x: mouse.x - panel.frame.minX, y: panel.frame.maxY - mouse.y)
        let dragging = spriteView.drag?.hasMoved == true
        let lounge = usingBundledArt ? beanbag.frame(at: now, activity: presentation.activity,
                                                    reduced: reduceMotion, night: night,
                                                    petting: !dragging && patEnabled && pat.pettingSofa(at: now)) : nil
        let head: PetPat.Head? = lounge == nil ? .upright : lounge?.patHead
        let reaction = pat.update(mouse: localMouse, bounds: spriteView.bounds, at: now,
                                  activity: presentation.activity,
                                  enabled: usingBundledArt && patEnabled && !dragging,
                                  pressed: spriteView.drag != nil || NSEvent.pressedMouseButtons != 0,
                                  tap: spriteView.pendingTap, reduced: reduceMotion, head: head)
        spriteView.pendingTap = nil
        let resting = behavior.resting(at: now, idleAtNight: night && idle && reaction == nil && lounge == nil,
                                       mouse: mouse, pet: panel.frame)
        sleepStart = resting ? (sleepStart ?? now) : nil
        let working = presentation.activity == .running
        let desk = usingBundledArt && (working || idle) && !dragging && lounge == nil
        helperPanel?.follow(panel, at: now, reduced: reduceMotion, enabled: usingBundledArt, desk: desk)
        spriteView.nod = 0
        let coffee = usingBundledArt && night && !dragging
        if coffee && lounge?.atDesk == true {
            spriteView.coffeeImage = poses?.coffee.first
        } else {
            spriteView.coffeeImage = coffee && working && lounge == nil ? poses?.coffeeImage(
                typingFrame: position ?? 0, cycle: Int(elapsed / animation.timing.duration), reduced: reduceMotion) : nil
        }
        let drawing = PetPose.choose(pat: reaction, sleep: sleepStart.map { now - $0 },
                                     working: working, typingFrame: position ?? 0, reduced: reduceMotion)
        let response = helperPanel?.response
        let quotaLook = desk ? quotaMood.look(at: now, reduced: reduceMotion,
            distracted: response != nil || drawing != nil || resting || pat.holdingGaze) : .none
        let canLook = idle && lounge == nil && !resting && !reduceMotion && !art.lookFrames.isEmpty
        if !canLook || reaction != nil { spriteView.gaze = PetGaze() }
        // The whole sofa moves with the panel, without interrupting its animation.
        if let lounge, let sofa, let poses {
            spriteView.frameImage = sofa.image(lounge, poses: poses, pat: reaction)
        } else if let run = spriteView.drag?.running(at: now),
           let animation = art.animations[run.direction.rawValue] {
            let frame = animation.timing.frame(at: run.elapsed) ?? (animation.frames.count - 1)
            spriteView.frameImage = animation.frames[reduceMotion ? 0 : frame]
        } else if desk, let response, let poses {
            spriteView.nod = response.nod
            spriteView.frameImage = response.image(in: poses)
        } else if usingBundledArt, let drawing, let poses {
            spriteView.frameImage = poses[drawing]
        } else if resting {
            spriteView.frameImage = art[.idle].frames[1]
        } else if quotaLook == .blink {
            spriteView.frameImage = animation.frames[working ? 3 : 1]
        } else if quotaLook == .ring, art.lookFrames.count == 16 {
            let above = quotaRing.abovePet
            spriteView.frameImage = working ? deskLooks[above ? 0 : 1] : art.lookFrames[above ? 0 : 8]
        } else if let time = PetBehavior.waveTime(waiting: presentation.activity == .waiting,
                                                  elapsed: elapsed, reduceMotion: reduceMotion),
                  let wave = art.animations["waving"], time < wave.timing.duration,
                  let frame = wave.timing.frame(at: time) {
            spriteView.frameImage = wave.frames[frame]
        } else if canLook && pat.holdingGaze && spriteView.frameImage != nil {
            return
        } else if canLook, let pose = spriteView.gaze.pose(
            mouse: mouse,
            eyes: CGPoint(x: panel.frame.midX, y: panel.frame.minY + panel.frame.height * 0.54),
            at: now
        ) {
            spriteView.frameImage = art.lookFrames[pose]
        } else if let position {
            spriteView.frameImage = animation.frames[reduceMotion ? 0 : position]
        } else {
            spriteView.frameImage = art[.idle].frames[0]
        }
    }
}
