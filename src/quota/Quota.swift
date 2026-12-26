import Foundation

/// One account-wide value. Records from different conversations are snapshots,
/// not increments. An older file discovered later must never roll the dial back.
struct QuotaReading: Equatable {
    static let duration: TimeInterval = 300 * 60
    static let week: TimeInterval = 10080 * 60
    let reported: Date
    let reset: Date
    let used: Double
    var weeklyUsed: Double? = nil
    var weeklyReset: Date? = nil
    var isWeekly = false

    // Both sources may reverse the two windows. A spent week stays relevant
    // even when the shorter window has already reset or wasn't returned.
    static func snapshot(at date: Date, windows: [(minutes: Int?, used: Double, reset: Int64?)]) -> Self? {
        func valid(_ duration: TimeInterval) -> (used: Double, reset: Date)? {
            guard let w = windows.first(where: { $0.minutes == Int(duration / 60) }),
                  (0...100).contains(w.used), let timestamp = w.reset else { return nil }
            let reset = Date(timeIntervalSince1970: Double(timestamp))
            guard reset > date, reset.timeIntervalSince(date) <= duration + 60 else { return nil }
            return (w.used, reset)
        }
        let weekly = valid(week)
        if let five = valid(duration) {
            return Self(reported: date, reset: five.reset, used: five.used,
                        weeklyUsed: weekly?.used, weeklyReset: weekly?.reset)
        }
        guard let weekly, weekly.used == 100 else { return nil }
        return Self(reported: date, reset: weekly.reset, used: 100,
                    weeklyUsed: 100, weeklyReset: weekly.reset, isWeekly: true)
    }

    func active(at now: Date) -> Self? {
        if weeklyUsed == 100, let weeklyReset, weeklyReset > now,
           used < 100 || weeklyReset >= reset {
            return Self(reported: reported, reset: weeklyReset, used: 100,
                        weeklyUsed: 100, weeklyReset: weeklyReset, isWeekly: true)
        }
        return reset > now ? self : nil
    }

    var fraction: Double { (100 - used) / 100 }
    var label: String {
        let left = 100 - used
        if left > 0 && left < 1 { return "<1%" }
        if left > 99 && left < 100 { return "99%" }
        return "\(Int(left.rounded()))%"
    }

    private struct Record: Decodable {
        struct Payload: Decodable {
            struct Limits: Decodable {
                struct Window: Decodable {
                    let window_minutes: Int?
                    let used_percent: Double
                    let resets_at: Int64?
                }
                let limit_id: String
                let primary: Window?
                let secondary: Window?
            }
            let type: String
            let rate_limits: Limits
        }
        let type: String
        let timestamp: String
        let payload: Payload
    }

    private static let marker = Data("\"rate_limits\"".utf8)
    static func parse(_ line: Data, date: (String) -> Date?) -> Self? {
        guard line.range(of: marker) != nil,
              let record = try? JSONDecoder().decode(Record.self, from: line),
              record.type == "event_msg", record.payload.type == "token_count",
              let reported = date(record.timestamp) else { return nil }
        let limits = record.payload.rate_limits
        guard limits.limit_id == "codex" else { return nil }
        return snapshot(at: reported, windows: [limits.primary, limits.secondary].compactMap { $0 }
            .map { ($0.window_minutes, $0.used_percent, $0.resets_at) })
    }
}

struct QuotaDisplay: Equatable {
    let usage: QuotaReading?
    let dial: String
    let title: String
    let detail: String

    init(_ reading: QuotaReading?, at now: Date) {
        guard let reading = reading?.active(at: now) else {
            usage = nil
            dial = "—"
            title = "Codex · 5 小时额度"
            detail = "等待 Codex 更新额度"
            return
        }
        usage = reading
        if reading.used == 100 {
            let seconds = Int(ceil(reading.reset.timeIntervalSince(now)))
            let minutes = (seconds + 59) / 60
            dial = seconds < 60 ? "＜1分" : String(format: "%d:%02d", minutes / 60, minutes % 60)
            let name = reading.isWeekly ? "周额度" : "5 小时额度"
            let countdown = minutes >= 1440 ? "\(minutes / 1440) 天 \(minutes % 1440 / 60) 小时" : "\(minutes) 分钟"
            title = name + "已用完 · " + (seconds < 60 ? "即将重置" : countdown + "后重置")
        } else {
            dial = reading.label
            title = "5 小时额度 · 剩余 " + reading.label
        }
        let time = Date.FormatStyle(date: .omitted, time: .omitted)
            .hour(.twoDigits(amPM: .omitted)).minute(.twoDigits)
            .locale(Locale(identifier: "zh_CN"))
        let calendar = Calendar.current
        let day: String
        if calendar.isDate(reading.reset, inSameDayAs: now) { day = "" }
        else if let tomorrow = calendar.date(byAdding: .day, value: 1, to: now),
                calendar.isDate(reading.reset, inSameDayAs: tomorrow) { day = "明天 " }
        else { day = reading.reset.formatted(.dateTime.month(.defaultDigits).day().locale(Locale(identifier: "zh_CN"))) + " " }
        detail = day + reading.reset.formatted(time) + " 重置  ·  " + reading.reported.formatted(time) + " 更新"
    }
}
