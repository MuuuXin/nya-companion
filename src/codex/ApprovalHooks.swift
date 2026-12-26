import Foundation

enum CompanionPaths {
    static let files = FileManager.default
    static let support = files.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/NyaCompanion", isDirectory: true)

    static var codexHome: URL {
        if let home = ProcessInfo.processInfo.environment["CODEX_HOME"], home.hasPrefix("/") {
            return URL(fileURLWithPath: home, isDirectory: true)
        }
        return files.homeDirectoryForCurrentUser.appendingPathComponent(".codex", isDirectory: true)
    }

    static var approvalInbox: URL {
        if let directory = ProcessInfo.processInfo.environment["NYACOMPANION_APPROVAL_INBOX"],
           directory.hasPrefix("/") {
            return URL(fileURLWithPath: directory, isDirectory: true)
        }
        return support.appendingPathComponent("approvals", isDirectory: true)
    }
}

struct ApprovalInbox {
    let directory: URL

    private func marker(for turn: Turn, kind: Approval) -> URL {
        directory.appendingPathComponent("\(turn.sessionID).\(turn.turnID).\(kind.rawValue).json")
    }

    func receive(_ data: Data, at timestamp: Date = Date()) throws {
        struct Input: Decodable {
            let session_id: String
            let turn_id: String
            let hook_event_name: String
        }

        let input = try JSONDecoder().decode(Input.self, from: data)
        guard Self.validID(input.session_id), Self.validID(input.turn_id) else { return }
        let turn = Turn(sessionID: input.session_id, turnID: input.turn_id)
        let kind: Approval
        switch input.hook_event_name {
        case "PermissionRequest":
            kind = .requested
        case "PreModelRequest":
            kind = .resumed
            guard FileManager.default.fileExists(atPath: marker(for: turn, kind: .requested).path) else { return }
        default:
            return
        }

        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        let event = ApprovalEvent(turn: turn, kind: kind, timestamp: timestamp)
        try JSONEncoder().encode(event).write(to: marker(for: turn, kind: kind), options: .atomic)
    }

    private static func validID(_ value: String) -> Bool {
        let bytes = value.utf8
        return (1...96).contains(bytes.count) && bytes.allSatisfy { byte in
            (48...57).contains(byte) || (65...90).contains(byte) ||
                (97...122).contains(byte) || byte == 45 || byte == 95
        }
    }

    func events(for turns: Set<Turn>) -> [ApprovalEvent] {
        turns.flatMap { turn in
            guard Self.validID(turn.sessionID), Self.validID(turn.turnID) else { return [ApprovalEvent]() }
            return [Approval.requested, .resumed].compactMap { kind in
                guard let data = try? Data(contentsOf: marker(for: turn, kind: kind)),
                      let event = try? JSONDecoder().decode(ApprovalEvent.self, from: data),
                      event.turn == turn, event.kind == kind else { return nil }
                return event
            }
        }
    }

    func prune(before cutoff: Date) {
        guard let entries = try? FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: [.contentModificationDateKey, .isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else { return }
        for url in entries where url.lastPathComponent.hasSuffix(".requested.json")
            || url.lastPathComponent.hasSuffix(".resumed.json") {
            guard let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .contentModificationDateKey]),
                  values.isRegularFile == true, let modified = values.contentModificationDate,
                  modified < cutoff else { continue }
            try? FileManager.default.removeItem(at: url)
        }
    }
}

enum HookConfiguration {
    private static let names = ["PermissionRequest", "PreModelRequest"]

    static func update(home: URL, executable: String, install: Bool) throws -> Bool {
        let manager = FileManager.default
        let url = home.appendingPathComponent("hooks.json")
        let existing: Data?
        do {
            let attributes = try manager.attributesOfItem(atPath: url.path)
            guard attributes[.type] as? FileAttributeType == .typeRegular else {
                throw ConfigurationError("hooks.json must be a regular file: \(url.path)")
            }
            existing = try Data(contentsOf: url)
        } catch let error as NSError where error.domain == NSCocoaErrorDomain &&
            (error.code == NSFileNoSuchFileError || error.code == NSFileReadNoSuchFileError) {
            existing = nil
        }
        var root: [String: Any] = [:]
        if let existing {
            guard let object = try JSONSerialization.jsonObject(with: existing) as? [String: Any] else {
                throw ConfigurationError("hooks.json must contain an object")
            }
            root = object
        } else if !install {
            return false
        }
        var hooks: [String: Any] = [:]
        if let value = root["hooks"] {
            guard let object = value as? [String: Any] else {
                throw ConfigurationError("hooks.json has an invalid hooks object")
            }
            hooks = object
        }
        let command = "exec " + shellQuote(executable) + " --codex-hook"
        var changed = false
        for name in names {
            guard hooks[name] == nil || hooks[name] is [[String: Any]] else {
                throw ConfigurationError("hooks.json has an invalid \(name) list")
            }
            let groups = hooks[name] as? [[String: Any]] ?? []
            var found = 0
            var updated = [[String: Any]]()
            for var group in groups {
                guard let handlers = group["hooks"] as? [[String: Any]] else {
                    updated.append(group)
                    continue
                }
                let kept = handlers.filter { handler in
                    let owned = handler["type"] as? String == "command" &&
                        handler["command"] as? String == command
                    if owned { found += 1 }
                    return !owned
                }
                if kept.count == handlers.count {
                    updated.append(group)
                } else if !kept.isEmpty {
                    group["hooks"] = kept
                    updated.append(group)
                }
            }
            if install && found == 1 { continue }
            if !install && found == 0 { continue }
            if install {
                updated.append(["hooks": [["type": "command", "command": command, "timeout": 1]]])
            }
            hooks[name] = updated.isEmpty ? nil : updated
            changed = true
        }
        guard changed else { return false }

        root["hooks"] = hooks
        try manager.createDirectory(at: home, withIntermediateDirectories: true,
                                    attributes: [.posixPermissions: 0o700])
        if let existing {
            guard try Data(contentsOf: url) == existing else {
                throw ConfigurationError("hooks.json changed during installation; retry")
            }
            let backup = home.appendingPathComponent(".nya-companion-hooks-\(UUID().uuidString).json")
            try existing.write(to: backup, options: .withoutOverwriting)
            try manager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: backup.path)
        } else if manager.fileExists(atPath: url.path) {
            throw ConfigurationError("hooks.json appeared during installation; retry")
        }
        let result = try JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys])
        try (result + Data([10])).write(to: url, options: .atomic)
        try manager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        return true
    }

    private static func shellQuote(_ text: String) -> String {
        "'" + text.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
}
