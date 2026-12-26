import Foundation

/// Only retain the latest Work lifecycle marker per route. A closed route
/// alone does not indicate whether the turn succeeded.
final class WorkSessionLog {
    static let root = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Logs/com.openai.codex", isDirectory: true)
    private static let marker = Data(" local Work session route conversationId=".utf8)
    private static let prefix = " info [browser-session-registry] IAB_LIFECYCLE "
    private let root: URL
    private let launched: Date
    private let processMarker: String
    private let utcDay = DateFormatter()
    private let iso = ISO8601DateFormatter()
    private var routes: [String: (time: Date, active: Bool)] = [:]
    private static let ownerSync = Data(" [electron-message-handler] IAB_LIFECYCLE received browser sidebar owner sync ".utf8)
    private var windows: [Int: (time: Date, id: String?)] = [:]
    var localWindows: Set<String>? {
        windows.isEmpty ? nil : Set(windows.values.compactMap { $0.id })
    }
    private var files: [URL: Cursor] = [:]
    private var discoverAt = Date.distantPast

    private struct Cursor {
        var inode: UInt64 = 0
        var offset: UInt64 = 0
        var lines = RolloutLines()
    }

    init(root: URL = WorkSessionLog.root, launched: Date, pid: pid_t) {
        self.root = root
        self.launched = launched
        processMarker = "-\(pid)-t0-"
        utcDay.locale = Locale(identifier: "en_US_POSIX")
        utcDay.timeZone = TimeZone(secondsFromGMT: 0)
        utcDay.dateFormat = "yyyy/MM/dd"
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    }

    func isActive(at now: Date) -> Bool {
        let cutoff = max(launched, now.addingTimeInterval(-7200))
        if now >= discoverAt {
            discoverAt = now.addingTimeInterval(2)
            var found = Set<URL>()
            for day in Set([utcDay.string(from: cutoff), utcDay.string(from: now)]) {
                let directory = root.appendingPathComponent(day, isDirectory: true)
                guard let urls = try? FileManager.default.contentsOfDirectory(
                    at: directory, includingPropertiesForKeys: nil) else { continue }
                for url in urls where url.pathExtension == "log"
                    && url.lastPathComponent.hasPrefix("codex-desktop-")
                    && url.lastPathComponent.contains(processMarker) {
                    found.insert(url)
                    if files[url] == nil { files[url] = Cursor() }
                }
            }
            files = files.filter { found.contains($0.key) }
        }
        for url in Array(files.keys) {
            guard var cursor = files[url],
                  let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
                  attrs[.type] as? FileAttributeType == .typeRegular,
                  let inode = (attrs[.systemFileNumber] as? NSNumber)?.uint64Value,
                  let size = (attrs[.size] as? NSNumber)?.uint64Value,
                  let modified = attrs[.modificationDate] as? Date, modified >= cutoff else { continue }
            if inode != cursor.inode || size < cursor.offset { cursor = Cursor(inode: inode) }
            guard size > cursor.offset, let handle = try? FileHandle(forReadingFrom: url) else { continue }
            defer { try? handle.close() }
            do {
                try handle.seek(toOffset: cursor.offset)
                while cursor.offset < size, let data = try handle.read(upToCount: 65536), !data.isEmpty {
                    cursor.offset += UInt64(data.count)
                    cursor.lines.append(data) { consume($0, since: cutoff, now: now) }
                }
                files[url] = cursor
            } catch { continue }
        }
        routes = routes.filter { $0.value.time >= cutoff }
        return routes.values.contains { $0.active }
    }

    private func consume(_ line: Data, since cutoff: Date, now: Date) {
        if line.range(of: Self.ownerSync) != nil, let text = String(data: line, encoding: .utf8) {
            let fields = text.split(separator: " ")
            guard let stamp = fields.first, let time = iso.date(from: String(stamp)),
                  time >= cutoff, time <= now.addingTimeInterval(2),
                  let route = fields.first(where: { $0.hasPrefix("ownerRoutePath=") }),
                  let window = fields.first(where: { $0.hasPrefix("windowId=") }),
                  let key = Int(window.dropFirst("windowId=".count)),
                  time >= (windows[key]?.time ?? .distantPast) else { return }
            windows[key] = (time, LocalRoute.id(String(route.dropFirst("ownerRoutePath=".count))))
            return
        }
        guard let marker = line.range(of: Self.marker),
              let header = String(data: line[..<marker.lowerBound], encoding: .utf8),
              let split = header.firstIndex(of: " "),
              let time = iso.date(from: String(header[..<split])),
              time >= cutoff, time <= now.addingTimeInterval(2) else { return }
        let active: Bool
        switch String(header[split...]) {
        case Self.prefix + "prepared": active = true
        case Self.prefix + "canceled": active = false
        default: return
        }
        let bytes = line[marker.upperBound...].prefix { $0 > 32 }
        let local = "local-chatgpt:"
        guard bytes.count <= 64, let id = String(data: bytes, encoding: .utf8),
              UUID(uuidString: id.hasPrefix(local) ? String(id.dropFirst(local.count)) : id) != nil
        else { return }
        if let last = routes[id], last.time > time || (last.time == time && !last.active) { return }
        routes[id] = (time, active)
    }
}
