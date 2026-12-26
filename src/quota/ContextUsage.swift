import Foundation
import SQLite3

struct ContextUsage: Equatable {
    let used: Int
    let capacity: Int

    var fraction: Double { min(1, Double(used) / Double(capacity)) }
    var label: String {
        if used > 0 && fraction < 0.01 { return "<1%" }
        if used < capacity && fraction > 0.99 { return "99%" }
        return "\(Int((fraction * 100).rounded()))%"
    }
    var detail: String {
        let format = IntegerFormatStyle<Int>.number.locale(Locale(identifier: "en_US"))
        return "\(used.formatted(format)) / \(capacity.formatted(format)) tokens"
    }

    // Only the latest model request occupies the context window. Total usage
    // counts shared prefixes again on every request.
    private static let token = Data("\"token_count\"".utf8)
    private static let compact = Data("\"compacted\"".utf8)

    static func consume(_ line: Data, into usage: inout ContextUsage?) {
        guard line.range(of: token) != nil || line.range(of: compact) != nil,
              let json = try? JSONSerialization.jsonObject(with: line) as? [String: Any] else { return }
        if json["type"] as? String == "compacted" {
            usage = nil
            return
        }
        guard json["type"] as? String == "event_msg",
              let event = json["payload"] as? [String: Any],
              event["type"] as? String == "token_count",
              let info = event["info"] as? [String: Any],
              let last = info["last_token_usage"] as? [String: Any],
              let used = last["total_tokens"] as? Int, used >= 0,
              let capacity = info["model_context_window"] as? Int, capacity > 0 else { return }
        usage = ContextUsage(used: used, capacity: capacity)
    }
}

struct ContextRow: Equatable {
    let id: String
    let title: String
    let running: Bool
    let usage: ContextUsage?
    var detail: String {
        (running ? "工作中" : "已打开") + "  ·  " + (usage?.detail ?? "等待 Codex 报告用量")
    }
}

struct LocalRoute {
    static func id(_ path: String) -> String? {
        let parts = path.split(separator: "?", maxSplits: 1).first?.split(separator: "/") ?? []
        guard parts.count == 2, parts[0] == "local", UUID(uuidString: String(parts[1])) != nil else { return nil }
        return parts[1].lowercased()
    }
}

/// Used only from the rollout monitor's serial queue. No database writes.
final class ContextDirectory {
    private let home: URL
    private var previous: [String: (title: String, file: URL)] = [:]
    private var nextRefresh = Date.distantPast
    private var lastIDs = Set<String>()
    private(set) var focused: Set<String> = []

    init(home: URL) { self.home = home }

    private func read(_ file: String, sql: String, ids: [String] = [],
                      visit: (OpaquePointer) -> Void) -> Bool {
        var db: OpaquePointer?
        defer { sqlite3_close(db) }
        guard sqlite3_open_v2(home.appendingPathComponent(file).path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK
        else { return false }
        var stmt: OpaquePointer?
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else { return false }
        for (index,id) in ids.enumerated() {
            sqlite3_bind_text(stmt, Int32(index + 1), id, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
        }
        while true {
            switch sqlite3_step(stmt) {
            case SQLITE_ROW: visit(stmt)
            case SQLITE_DONE: return true
            default: return false
            }
        }
    }

    func reset() {
        previous.removeAll()
        focused.removeAll()
        lastIDs.removeAll()
        nextRefresh = .distantPast
    }

    // The active desktop route can point to a conversation last modified
    // before the current app launch, so it also needs a historical lookup.
    func refresh(at date: Date, running: Set<String>, windows: Set<String>?) -> [URL] {
        let changed = windows.map { $0 != focused } ?? false
        if date < nextRefresh && !changed && lastIDs == running { return [] }
        nextRefresh = date.addingTimeInterval(1.5)
        lastIDs = running
        if let windows {
            focused = windows
        } else {
            struct Route: Decodable { let route: String }
            var ids = Set<String>()
            if read(".codex-global-state.sqlite", sql: "SELECT value FROM settings WHERE key='desktop-last-route-v1'", visit: { stmt in
                guard let value = sqlite3_column_text(stmt, 0),
                      let data = String(cString: value).data(using: .utf8),
                      let route = try? JSONDecoder().decode(Route.self, from: data).route,
                      let id = LocalRoute.id(route) else { return }
                ids.insert(id)
            }) {
                focused = ids
            }
        }
        let ids = Array(focused.union(running))
        previous = previous.filter { ids.contains($0.key) }
        guard !ids.isEmpty else { return [] }
        let slots = Array(repeating: "?", count: ids.count).joined(separator: ",")
        let sql = "SELECT id, COALESCE(NULLIF(name,''),title,''), rollout_path FROM threads WHERE archived=0 AND id IN (\(slots))"
        var records: [String: (title: String, file: URL)] = [:]
        if read("state_5.sqlite", sql: sql, ids: ids, visit: { stmt in
            guard let rawID = sqlite3_column_text(stmt, 0), let rawTitle = sqlite3_column_text(stmt, 1),
                  let path = sqlite3_column_text(stmt, 2) else { return }
            let file = URL(fileURLWithPath: String(cString: path)).standardizedFileURL
            let id = String(cString: rawID)
            guard file.path.hasPrefix(self.home.appendingPathComponent("sessions").standardizedFileURL.path + "/"),
                  file.lastPathComponent.hasSuffix("-" + id + ".jsonl") else { return }
            let title = String(cString: rawTitle).split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
            records[id] = (title, file)
        }) { previous = records }
        return focused.compactMap { previous[$0]?.file }
    }

    func title(for id: String) -> String? {
        guard let title = previous[id]?.title, !title.isEmpty else { return nil }
        return String(title.prefix(48))
    }

    func row(id: String, running: Bool, usage: ContextUsage?) -> ContextRow {
        let title = previous[id]?.title ?? ""
        return ContextRow(id: id, title: title.isEmpty ? "Codex · " + id.prefix(8) : title,
                          running: running, usage: usage)
    }
}
