import SwiftUI
import AppKit

private func check(_ library: SceneLibrary) throws {
    var total = 0
    for scene in Scene.allCases {
        for night in scene.supportsNight ? [false, true] : [false] {
            for gesture in scene.head == nil ? [.left] : GestureMode.allCases {
                let frames = library.timeline(scene, night: night, gesture: gesture)
                guard !frames.isEmpty, frames.allSatisfy({ $0.ms > 0 && $0.art.width * 13 == $0.art.height * 12 }) else {
                    throw ConfigurationError("帧尺寸或时长无效 \(scene.rawValue)")
                }
                let labels = frames.map(\.label)
                switch scene {
                case .sleepPat where gesture != .stroke:
                    let keys = gesture == .left ? [0,1,2,3,2,1,0] : [0,1,4,5,4,1,0]
                    precondition(labels == keys.map { "侧睡/0\($0)" })
                case .standPat: precondition(labels.contains("站姿/06"))
                case .workPat: precondition(frames.allSatisfy { ($0.steam != nil) == night })
                case .limit, .weekLimit:
                    precondition(labels.prefix(7) == ["pauseTyping", "closing", "closed", "pushOff", "airborne", "falling", "resting"])
                    precondition(labels.last == (night ? "asleep" : "resting"))
                case .roll: precondition(labels == ["resting","leaning","onSide","asleep","onSide","leaning","resting"])
                case .runLeft, .runRight: precondition(frames.count == 8)
                default: break
                }
                total += 1
            }
        }
    }
    for path in CommandLine.arguments.dropFirst(2) {
        let draft = try Draft(folder: URL(fileURLWithPath: path))
        print("载入 \(draft.frames.count) 张手修帧")
    }
    print("已检查 \(Scene.allCases.count) 组动作，共 \(total) 种播放组合")
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

do {
    let library = try SceneLibrary()
    if CommandLine.arguments.dropFirst().first == "--check" {
        try check(library)
        exit(0)
    }
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.regular)
    let menu = NSMenu()
    let main = menu.addItem(withTitle: "动画调试器", action: nil, keyEquivalent: "")
    let submenu = NSMenu()
    submenu.addItem(withTitle: "关闭窗口", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
    submenu.addItem(withTitle: "退出动画调试器", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
    main.submenu = submenu
    app.mainMenu = menu
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1024, height: 768),
                          styleMask: [.titled,.closable,.miniaturizable,.resizable], backing: .buffered, defer: false)
    window.title = "NyaCompanion动画调试器"
    window.isReleasedWhenClosed = false
    let view = NSHostingView(rootView: Player(library))
    window.contentView = view
    window.setContentSize(NSSize(width: 1024, height: 768))
    window.center()
    if CommandLine.arguments.count == 3 && CommandLine.arguments[1] == "--snapshot" {
        view.layoutSubtreeIfNeeded()
        guard let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { exit(2) }
        view.cacheDisplay(in: view.bounds, to: bitmap)
        try bitmap.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: CommandLine.arguments[2]))
        exit(0)
    }
    window.makeKeyAndOrderFront(nil)
    app.activate(ignoringOtherApps: true)
    withExtendedLifetime(delegate) { app.run() }
} catch {
    FileHandle.standardError.write(Data((error.localizedDescription + "\n").utf8))
    exit(1)
}
