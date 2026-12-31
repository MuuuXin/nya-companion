import AppKit
import Foundation

private func printError(_ message: String) {
    FileHandle.standardError.write(Data((message + "\n").utf8))
}

let arguments = Array(CommandLine.arguments.dropFirst())
switch arguments.first {
case "--quit-installed":
    // Only quit the existing install in the user's Applications directory.
    let target = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications/NyaCompanion.app")
    let matches = NSRunningApplication.runningApplications(withBundleIdentifier: "local.nyacompanion.desktop")
        .filter { $0.processIdentifier != ProcessInfo.processInfo.processIdentifier &&
            $0.bundleURL?.standardizedFileURL.path == target.standardizedFileURL.path }
    for app in matches { _ = app.terminate() }
    let deadline = Date(timeIntervalSinceNow: 4)
    while matches.contains(where: { !$0.isTerminated }) {
        if Date() >= deadline {
            printError("请从爪印菜单退出旧版 NyaCompanion 后重试。")
            exit(1)
        }
        RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.05))
    }
case "--codex-hook":
    // A desktop-animation signal must never delay a user's tool or issue an approval decision.
    let input = FileHandle.standardInput.readDataToEndOfFile()
    try? ApprovalInbox(directory: CompanionPaths.approvalInbox).receive(input)
case "--configure-hooks":
    do {
        guard arguments.count == 3, ["install", "remove"].contains(arguments[1]),
              arguments[2].hasPrefix("/") else {
            throw ConfigurationError("Usage: --configure-hooks install|remove /absolute/path/to/NyaCompanion")
        }
        let changed = try HookConfiguration.update(home: CompanionPaths.codexHome, executable: arguments[2],
                                                   install: arguments[1] == "install")
        print(changed ? "Updated Codex hooks." : "No changes to Codex hooks.")
    } catch {
        printError(error.localizedDescription)
        exit(1)
    }
case "--validate-bundle":
    do {
        let loaded = try PetResources.bundled.load()
        let helpers = try PetResources.bundled.loadHelpers()
        let looks = try PetResources.bundled.loadQuotaLooks()
        print("Loaded \(helpers.count) helper poses, \(looks.count) quota looks, \(loaded.art.animations.count) animations, \(loaded.art.lookFrames.count) gaze poses, " +
              "\(loaded.poses.frames.count) standing and dozing frames, \(loaded.poses.work.count) work pat frames, " +
              "\(loaded.poses.puzzled.count) puzzled looks, \(loaded.poses.coffee.count) coffee frames, " +
              "\(loaded.sofa.frames.count) sofa frames, \(loaded.sofa.leap.count) leap frames and \(loaded.sofa.pats.count) sofa pat frames.")
    } catch {
        printError(error.localizedDescription)
        exit(1)
    }
case "--validate-art":
    do {
        guard (3...4).contains(arguments.count) else {
            throw ConfigurationError("Usage: --validate-art ATLAS TIMING [DRAG_ATLAS]")
        }
        let art = try PetArt.load(atlas: URL(fileURLWithPath: arguments[1]),
                                  timing: URL(fileURLWithPath: arguments[2]),
                                  dragAtlas: arguments.count == 4 ? URL(fileURLWithPath: arguments[3]) : nil)
        let count = art.animations.values.reduce(0) { $0 + $1.frames.count }
        print("\(art.animations.count) animations, \(count) frames, \(art.lookFrames.count) gaze poses")
    } catch {
        printError(error.localizedDescription)
        exit(1)
    }
case "--probe":
    guard arguments.count == 2, let seconds = Double(arguments[1]), seconds > 0, seconds <= 300 else {
        printError("Usage: --probe SECONDS")
        exit(1)
    }
    let monitor = RolloutMonitor(sessions: CompanionPaths.codexHome.appendingPathComponent("sessions"),
                                 inbox: ApprovalInbox(directory: CompanionPaths.approvalInbox)) { state in
        print("\(ISO8601DateFormatter().string(from: Date())) \(state.activity.rawValue)")
        fflush(stdout)
    }
    let desktop = runningCodexDesktop()
    let launch = desktop?.launchDate
    print(launch == nil ? "Codex desktop is not running." : "Monitoring the running Codex desktop.")
    fflush(stdout)
    monitor.start(desktopLaunchedAt: launch, pid: desktop?.processIdentifier)
    RunLoop.current.run(until: Date(timeIntervalSinceNow: seconds))
    monitor.stop()
case nil:
    let application = NSApplication.shared
    let delegate = PetApplication()
    application.setActivationPolicy(.accessory)
    application.delegate = delegate
    withExtendedLifetime(delegate) { application.run() }
default:
    printError("Unknown NyaCompanion option.")
    exit(1)
}
