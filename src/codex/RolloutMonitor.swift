import CoreServices
import Foundation

struct RolloutDecoder {
    private let fractional = ISO8601DateFormatter()
    private let plain = ISO8601DateFormatter()
    private static let sessionMarker = Data("\"session_meta\"".utf8)
    private static let eventMarker = Data("\"event_msg\"".utf8)
    private static let lifecycleMarkers = ["task_started", "task_complete", "turn_aborted"]
        .map { Data(("\"" + $0 + "\"").utf8) }

    init() {
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    }

    func quota(from line: Data) -> QuotaReading? {
        QuotaReading.parse(line) { fractional.date(from: $0) ?? plain.date(from: $0) }
    }

    private static let usageMarker = Data("\"usage_limit_exceeded\"".utf8)
    func usageLimitReached(from line: Data) -> Date? {
        guard line.range(of: Self.usageMarker) != nil,
              let json = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
              json["type"] as? String == "event_msg",
              let payload = json["payload"] as? [String: Any],
              let type = payload["type"] as? String,
              let time = json["timestamp"] as? String else { return nil }
        let error: [String: Any]?
        switch type {
        case "task_complete": error = payload["error"] as? [String: Any]
        case "error": error = payload
        default: return nil
        }
        guard error?["codex_error_info"] as? String == "usage_limit_exceeded" else { return nil }
        return fractional.date(from: time) ?? plain.date(from: time)
    }

    func sessionID(from line: Data) -> String? {
        guard line.range(of: Self.sessionMarker) != nil,
              let json = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
              json["type"] as? String == "session_meta",
              let payload = json["payload"] as? [String: Any],
              payload["originator"] as? String == "Codex Desktop",
              let source = payload["source"] as? String,
              ["vscode", "desktop"].contains(source.lowercased()) else { return nil }
        return payload["id"] as? String
    }

    func event(from line: Data, sessionID: String, live: Bool) -> RolloutEvent? {
        guard line.range(of: Self.eventMarker) != nil,
              Self.lifecycleMarkers.contains(where: { line.range(of: $0) != nil }),
              let json = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
              json["type"] as? String == "event_msg",
              let payload = json["payload"] as? [String: Any],
              let type = payload["type"] as? String,
              let turnID = payload["turn_id"] as? String,
              let time = json["timestamp"] as? String,
              let date = fractional.date(from: time) ?? plain.date(from: time) else { return nil }
        let turn = Turn(sessionID: sessionID, turnID: turnID)
        let kind: Lifecycle
        switch type {
        case "task_started":
            kind = .started
        case "task_complete":
            let error = payload["error"]
            kind = error == nil || error is NSNull ? .finished : .failed
        case "turn_aborted":
            kind = .interrupted
        default:
            return nil
        }
        return RolloutEvent(turn: turn, kind: kind, timestamp: date, observedLive: live)
    }
}

struct RolloutLines {
    static let maxSize = 2 * 1024 * 1024
    private var partial = Data()
    private var discarding = false

    mutating func skipPartialLine() { discarding = true }

    mutating func append(_ bytes: Data, consume: (Data) -> Void) {
        var start = bytes.startIndex
        while start < bytes.endIndex {
            let newline = bytes[start...].firstIndex(of: 10)
            let end = newline ?? bytes.endIndex
            if !discarding {
                if partial.count + (end - start) <= Self.maxSize {
                    partial.append(contentsOf: bytes[start..<end])
                } else {
                    partial.removeAll(keepingCapacity: true)
                    discarding = true
                }
            }
            guard newline != nil else { return }
            if !discarding { consume(partial) }
            partial.removeAll(keepingCapacity: true)
            discarding = false
            start = end + 1
        }
    }
}

private struct RolloutCursor {
    let identity: UInt64
    let sessionID: String?
    var isChild = false
    var helperID: String?
    var helperTurn: Turn?
    var offset: UInt64 = 0
    var modified: Date = .distantPast
    var usage: ContextUsage?
    var active: Set<Turn> = []
    var lines = RolloutLines()

    mutating func read(_ handle: FileHandle, consume: (Data) -> Void) throws {
        try handle.seek(toOffset: offset)
        while let bytes = try handle.read(upToCount: 64 * 1024), !bytes.isEmpty {
            offset += UInt64(bytes.count)
            lines.append(bytes, consume: consume)
        }
    }

    static func open(_ handle: FileHandle, identity: UInt64, size: UInt64,
                     decoder: RolloutDecoder) throws -> RolloutCursor {
        var sessionID: String?
        var foundHeader = false
        var isChild = false
        var helperID: String?
        var historyEnd = 0
        var reader = RolloutLines()
        while !foundHeader, let bytes = try handle.read(upToCount: 64 * 1024), !bytes.isEmpty {
            reader.append(bytes) { line in
                guard !foundHeader else { return }
                foundHeader = true
                sessionID = decoder.sessionID(from: line)
                // Child sessions can report a newer quota while the main task
                // waits. They never change task status or trigger a notice.
                if sessionID == nil,
                   let json = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
                   json["type"] as? String == "session_meta",
                   let meta = json["payload"] as? [String: Any],
                   meta["originator"] as? String == "Codex Desktop",
                   let source = meta["source"] as? [String: Any], source["subagent"] != nil {
                    isChild = true
                    // Automatic reviews also have a subagent source. Only animated workers
                    // have thread_spawn metadata, and may inherit their parent's turns.
                    if let agent = source["subagent"] as? [String: Any],
                       agent["thread_spawn"] is [String: Any], let id = meta["id"] as? String, !id.isEmpty {
                        helperID = id
                        historyEnd = meta["subagent_history_start_ordinal"] as? Int ?? 0
                    }
                }
            }
        }
        guard foundHeader else { return RolloutCursor(identity: identity, sessionID: nil) }
        var cursor = RolloutCursor(identity: identity, sessionID: sessionID, isChild: isChild, helperID: helperID)
        // Ordinal zero is the header. Count physical lines, even those over maxSize.
        // A partially written fork must be reopened once copying has finished.
        if historyEnd > 0 {
            try handle.seek(toOffset: 0)
            var remaining = historyEnd
            while remaining > 0 {
                guard let chunk = try handle.read(upToCount: 64 * 1024), !chunk.isEmpty else {
                    throw CocoaError(.fileReadCorruptFile)
                }
                var start = chunk.startIndex
                while remaining > 0, let end = chunk[start...].firstIndex(of: 10) {
                    remaining -= 1
                    start = end + 1
                }
                cursor.offset += UInt64(remaining == 0 ? start : chunk.count)
            }
        }
        // Recover recent activity without decoding an entire long conversation.
        let lookback: UInt64 = 16 * 1024 * 1024
        if size > lookback && size - lookback > cursor.offset {
            cursor.offset = size - lookback
            try handle.seek(toOffset: cursor.offset - 1)
            if try handle.read(upToCount: 1) != Data([10]) { cursor.lines.skipPartialLine() }
        }
        return cursor
    }
}

final class RolloutMonitor {
    private let queue = DispatchQueue(label: "local.nya-companion.codex-events", qos: .utility)
    private let sessions: URL
    private let inbox: ApprovalInbox
    private let decoder = RolloutDecoder()
    private let output: (Presentation) -> Void
    private let directory: ContextDirectory
    private let completed: (String?) -> Void
    private let helpers: (HelperUpdate) -> Void
    private var lastHelpers: Set<Turn> = []
    private var reports: [Turn: Lifecycle] = [:]
    private let contexts: (([ContextRow]) -> Void)?
    private let quota: (QuotaDisplay?) -> Void
    private var quotaTracker = QuotaTracker()
    private var lastDisplay: QuotaDisplay?
    private var nextQuotaCheck = Date.distantPast
    private let readAccount: ((Date) -> QuotaReading?)?
    private var queryID: UUID?
    private var retryAfter = Date.distantPast
    private var failureDelay: TimeInterval = 15
    private var inspectingQuota = false
    private var lastRows: [ContextRow] = []
    private var state = CodexState()
    private var desktopStarted: Date?
    private var workLog: WorkSessionLog?
    private var observeFrom = Date()
    private var cursors: [URL: RolloutCursor] = [:]
    private var stream: FSEventStreamRef?
    private var timer: DispatchSourceTimer?
    private var lastScan: Date = .distantPast
    private var lastPrune: Date = .distantPast

    init(sessions: URL, inbox: ApprovalInbox, contexts: (([ContextRow]) -> Void)? = nil,
         readAccount: ((Date) -> QuotaReading?)? = nil,
         quota: @escaping (QuotaDisplay?) -> Void = { _ in },
         helpers: @escaping (HelperUpdate) -> Void = { _ in },
         completed: @escaping (String?) -> Void = { _ in },
         output: @escaping (Presentation) -> Void) {
        self.sessions = sessions.standardizedFileURL
        self.inbox = inbox
        self.directory = ContextDirectory(home: sessions.deletingLastPathComponent())
        self.completed = completed
        self.helpers = helpers
        self.contexts = contexts
        self.readAccount = readAccount
        self.quota = quota
        self.output = output
    }

    func start(desktopLaunchedAt: Date?, pid: pid_t? = nil) {
        queue.async { [self] in
            self.observeFrom = Date()
            self.setDesktopDate(desktopLaunchedAt, pid: pid)
            self.startFileEvents()
            let timer = DispatchSource.makeTimerSource(queue: self.queue)
            timer.schedule(deadline: .now(), repeating: .milliseconds(250), leeway: .milliseconds(35))
            timer.setEventHandler { [weak monitor = self] in monitor?.tick() }
            self.timer = timer
            timer.resume()
        }
    }

    func desktopChanged(launchedAt: Date?, pid: pid_t?) {
        queue.async { self.setDesktopDate(launchedAt, pid: pid) }
    }

    func endReaction(_ revision: UInt64) {
        queue.async {
            self.state.endReaction(revision: revision)
            self.publish()
        }
    }

    func stop() {
        queue.sync {
            queryID = nil
            timer?.cancel()
            timer = nil
            if let stream {
                FSEventStreamStop(stream)
                FSEventStreamInvalidate(stream)
                FSEventStreamRelease(stream)
                self.stream = nil
            }
        }
    }

    private func setDesktopDate(_ date: Date?, pid: pid_t?) {
        guard desktopStarted != date else { return }
        desktopStarted = date
        cursors.removeAll()
        reports.removeAll()
        quotaTracker = QuotaTracker()
        queryID = nil
        retryAfter = .distantPast
        failureDelay = 15
        nextQuotaCheck = .distantPast
        state.reset()
        directory.reset()
        workLog = nil
        if let date, let pid {
            workLog = WorkSessionLog(launched: date, pid: pid)
            state.setWorkActive(workLog?.isActive(at: Date()) == true)
        }
        if date != nil { scan(live: false) }
        publish()
    }

    private func startFileEvents() {
        let path = sessions.path
        guard stream == nil, FileManager.default.fileExists(atPath: path) else { return }
        var context = FSEventStreamContext()
        context.info = Unmanaged.passUnretained(self).toOpaque()
        let flags = kFSEventStreamCreateFlagUseCFTypes | kFSEventStreamCreateFlagFileEvents |
            kFSEventStreamCreateFlagNoDefer | kFSEventStreamCreateFlagWatchRoot
        guard let newStream = FSEventStreamCreate(nil, { _, info, count, rawPaths, flags, _ in
            guard let info, let paths = unsafeBitCast(rawPaths, to: CFArray.self) as? [String] else { return }
            let monitor = Unmanaged<RolloutMonitor>.fromOpaque(info).takeUnretainedValue()
            monitor.changed(paths: paths, flags: flags, count: count)
        }, &context, [path] as CFArray, FSEventStreamEventId(kFSEventStreamEventIdSinceNow),
        0.12, FSEventStreamCreateFlags(flags)) else { return }
        FSEventStreamSetDispatchQueue(newStream, queue)
        if FSEventStreamStart(newStream) {
            stream = newStream
        } else {
            FSEventStreamInvalidate(newStream)
            FSEventStreamRelease(newStream)
        }
    }

    private func changed(paths: [String], flags: UnsafePointer<FSEventStreamEventFlags>, count: Int) {
        guard desktopStarted != nil else { return }
        let requiresScan = FSEventStreamEventFlags(kFSEventStreamEventFlagMustScanSubDirs |
            kFSEventStreamEventFlagRootChanged | kFSEventStreamEventFlagItemIsDir)
        if (0..<min(count, paths.count)).contains(where: { flags[$0] & requiresScan != 0 }) {
            scan(live: true)
        } else {
            for path in Set(paths) where isRollout(URL(fileURLWithPath: path)) {
                update(URL(fileURLWithPath: path), live: true)
            }
        }
        publish()
    }

    private func tick() {
        let now = Date()
        if let workLog { state.setWorkActive(workLog.isActive(at: now)) }
        if now.timeIntervalSince(lastPrune) >= 3600 {
            lastPrune = now
            inbox.prune(before: now.addingTimeInterval(-7 * 24 * 3600))
        }
        if desktopStarted != nil, now.timeIntervalSince(lastScan) >= (stream == nil ? 0.5 : 3) {
            startFileEvents()
            scan(live: true)
        } else if desktopStarted != nil {
            // A final usage snapshot can follow task_complete or come from a
            // child that has no tracked turn. Keep tailing recent writers.
            let recent = now.addingTimeInterval(-30)
            let files = cursors.compactMap { url, cursor in
                !cursor.active.isEmpty || cursor.helperTurn != nil || ((cursor.sessionID != nil || cursor.isChild) &&
                    cursor.modified >= recent) ? url : nil
            }
            for url in files { update(url, live: true) }
        }
        publish()
    }

    private func scan(live: Bool) {
        lastScan = Date()
        let keys: [URLResourceKey] = [.isRegularFileKey, .contentModificationDateKey]
        guard let earliest = desktopStarted,
              let files = FileManager.default.enumerator(at: sessions, includingPropertiesForKeys: keys,
                                                          options: [.skipsHiddenFiles]) else { return }
        let cutoff = live ? earliest : min(earliest, Date().addingTimeInterval(-QuotaReading.duration))
        let weekStart = Date().addingTimeInterval(-QuotaReading.week)
        var older: [(URL, Date)] = []
        var present = Set<URL>()
        for case let url as URL in files where isRollout(url) {
            present.insert(url)
            guard let values = try? url.resourceValues(forKeys: Set(keys)),
                  values.isRegularFile == true, let modified = values.contentModificationDate,
                  modified != cursors[url]?.modified else { continue }
            if modified >= cutoff { update(url, live: live) }
            else if !live && modified >= weekStart { older.append((url, modified)) }
        }
        // On restart a weekly block may outlast the entire five-hour history.
        // Stop as soon as the remaining files predate the newest weekly report.
        for (url, modified) in older.sorted(by: { $0.1 > $1.1 }) {
            if let last = quotaTracker.lastWeeklyReport, last > modified { break }
            update(url, live: false)
        }
        for missing in Set(cursors.keys).subtracting(present) { remove(missing) }
    }

    private func update(_ url: URL, live: Bool) {
        guard let earliest = desktopStarted else { return }
        let attributes: [FileAttributeKey: Any]
        do {
            attributes = try FileManager.default.attributesOfItem(atPath: url.path)
        } catch let error as NSError {
            if error.domain == NSCocoaErrorDomain &&
                (error.code == NSFileNoSuchFileError || error.code == NSFileReadNoSuchFileError) {
                remove(url)
            }
            return
        }
        guard attributes[.type] as? FileAttributeType == .typeRegular,
              let identity = (attributes[.systemFileNumber] as? NSNumber)?.uint64Value,
              let size = (attributes[.size] as? NSNumber)?.uint64Value,
              let modified = attributes[.modificationDate] as? Date,
              modified >= earliest || (!live && modified >= Date().addingTimeInterval(-QuotaReading.week)) ||
                directory.focused.contains(String(url.deletingPathExtension().lastPathComponent.suffix(36))) else {
            remove(url)
            return
        }
        if let previous = cursors[url], previous.identity != identity || previous.offset > size {
            remove(url)
        }
        if cursors[url]?.offset == size { return }
        guard let handle = try? FileHandle(forReadingFrom: url) else { return }
        defer { try? handle.close() }
        do {
            var cursor = try cursors[url] ?? RolloutCursor.open(handle, identity: identity, size: size, decoder: decoder)
            var active = cursor.active
            var usage = cursor.usage
            let sessionID = cursor.sessionID
            let helperID = cursor.helperID
            var helperTurn = cursor.helperTurn
            if sessionID != nil || cursor.isChild {
                let now = Date()
                try cursor.read(handle) { line in
                    if quotaTracker.consume(line, decoder: decoder, now: now) {
                        nextQuotaCheck = .distantPast
                    }
                    if let helperID {
                        guard let event = decoder.event(from: line, sessionID: helperID, live: live),
                              event.timestamp >= earliest else { return }
                        if event.kind == .started {
                            helperTurn = event.turn
                        } else if helperTurn == event.turn {
                            helperTurn = nil
                            if live, event.timestamp >= observeFrom, abs(event.timestamp.timeIntervalSince(now)) < 10,
                               event.kind == .finished || event.kind == .failed {
                                reports[event.turn] = event.kind
                            }
                        }
                        return
                    }
                    guard let sessionID else { return }
                    if contexts != nil { ContextUsage.consume(line, into: &usage) }
                    guard let record = decoder.event(from: line, sessionID: sessionID, live: live),
                          record.timestamp >= earliest else { return }
                    let event = RolloutEvent(turn: record.turn, kind: record.kind,
                                             timestamp: record.timestamp,
                                             observedLive: live && record.timestamp >= observeFrom)
                    state.apply(event)
                    if event.kind == .started {
                        active.insert(event.turn)
                    } else {
                        // A background task can finish while another session is still running.
                        if active.remove(event.turn) != nil, event.observedLive, event.kind == .finished,
                           abs(event.timestamp.timeIntervalSinceNow) < 10 {
                            completed(directory.title(for: sessionID))
                        }
                    }
                }
            } else if size > 0 {
                // Ignore a known non-desktop source. Retry if its first line was still being written.
                try handle.seek(toOffset: 0)
                if let bytes = try handle.read(upToCount: min(Int(size), RolloutLines.maxSize)),
                   bytes.contains(10) {
                    cursor.offset = size
                }
            }
            cursor.usage = usage
            cursor.active = active
            cursor.helperTurn = helperTurn
            cursor.modified = modified
            if cursor.offset > 0 { cursors[url] = cursor }
        } catch {
            // A later notification or rescan retries a temporarily unreadable file.
        }
    }

    private func remove(_ url: URL) {
        guard let cursor = cursors.removeValue(forKey: url) else { return }
        state.removeTurns(cursor.active)
    }

    func inspectingQuota(_ value: Bool) {
        queue.async {
            self.inspectingQuota = value
            guard value, self.desktopStarted != nil else { return }
            self.scan(live: true)
            self.publish()
        }
    }

    private func refreshAccount(at now: Date, expired: Bool) {
        guard let readAccount, desktopStarted != nil, queryID == nil else { return }
        let current = quotaTracker.reading?.active(at: now)
        let stale = now.timeIntervalSince(current?.reported ?? .distantPast)
        let working = !state.activeTurns.isEmpty || state.presentation.activity == .running
        let due = (current?.reset ?? .distantPast) <= now || stale >= (inspectingQuota ? 5 : 15)
        guard expired || (now >= retryAfter && (inspectingQuota || working) && due) else { return }
        let id = UUID()
        queryID = id
        let callback = queue
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let response = readAccount(now)
            callback.async { [weak self] in
                guard let self, self.queryID == id else { return }
                self.queryID = nil
                let received = Date()
                guard let response, response.active(at: received) != nil else {
                    self.retryAfter = received.addingTimeInterval(self.failureDelay)
                    self.failureDelay = min(120, 2 * self.failureDelay)
                    return
                }
                self.failureDelay = 15
                self.retryAfter = received.addingTimeInterval(15)
                // Compare by request start so a slow reply cannot replace a
                // newer local event, including a final usage denial.
                guard response.reported >= (self.quotaTracker.reading?.reported ?? .distantPast),
                      self.quotaTracker.accept(response, now: received) else { return }
                self.nextQuotaCheck = .distantPast
                self.publish()
            }
        }
    }

    private func publish() {
        if desktopStarted != nil {
            let running = Set(state.activeTurns.map(\.sessionID))
            for url in directory.refresh(at: Date(), running: running, windows: workLog?.localWindows) {
                update(url, live: false)
            }
        }
        let now = Date()
        let expired = lastDisplay?.usage.map { $0.reset <= now } ?? false
        if expired || now >= nextQuotaCheck {
            let display = desktopStarted == nil ? nil : QuotaDisplay(quotaTracker.reading, at: now)
            if display != lastDisplay { lastDisplay = display; quota(display) }
            nextQuotaCheck = now.addingTimeInterval(1)
        }
        refreshAccount(at: now, expired: expired)
        if let contexts {
            let running = Set(state.activeTurns.map(\.sessionID))
            var rows: [ContextRow] = []
            var seen = Set<String>()
            for cursor in cursors.values {
                guard let id = cursor.sessionID, running.contains(id) || directory.focused.contains(id),
                      seen.insert(id).inserted else { continue }
                rows.append(directory.row(id: id, running: running.contains(id), usage: cursor.usage))
            }
            rows.sort { $0.id < $1.id }
            if rows != lastRows { lastRows = rows; contexts(rows) }
        }

        let workers = Set(cursors.values.compactMap(\.helperTurn))
        if workers != lastHelpers || !reports.isEmpty {
            helpers(HelperUpdate(active: workers, reports: reports))
            lastHelpers = workers
            reports.removeAll()
        }

        let previous = state.presentation
        state.setApprovals(inbox.events(for: state.activeTurns))
        let next = state.refresh()
        if previous != next { output(next) }
    }

    private func isRollout(_ url: URL) -> Bool {
        url.pathExtension == "jsonl" && url.lastPathComponent.hasPrefix("rollout-")
    }
}
