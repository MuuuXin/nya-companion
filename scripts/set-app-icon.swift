import AppKit

// Finder honours the alpha channel of a custom icon even when macOS puts
// the bundle icon on a tile. Apply this only to the local installation.
guard CommandLine.arguments.count == 3,
      let bundle = Bundle(path: CommandLine.arguments[1]),
      bundle.bundleIdentifier == "local.nyacompanion.desktop",
      let head = NSImage(contentsOfFile: CommandLine.arguments[2]), head.isValid else {
    FileHandle.standardError.write(Data("请提供 NyaCompanion.app 和透明头像 PNG 的路径。\n".utf8))
    exit(1)
}
guard NSWorkspace.shared.setIcon(head, forFile: bundle.bundlePath, options: []) else {
    FileHandle.standardError.write(Data("Finder 未能设置 NyaCompanion 的自定图标。\n".utf8))
    exit(1)
}
