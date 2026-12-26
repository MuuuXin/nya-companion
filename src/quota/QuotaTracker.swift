import Foundation

/// Reports from concurrent sessions can arrive out of order, and a short
/// window update may omit the week. Keep the newest value for each window.
struct QuotaTracker {
    private var latest: QuotaReading?
    private var weekly: QuotaReading?
    private var denied: Date?
    var lastWeeklyReport: Date? { weekly?.reported }

    var reading: QuotaReading? {
        guard var result = latest else { return weekly }
        if let weekly, let reset = weekly.weeklyReset, reset > result.reported {
            result.weeklyUsed = weekly.weeklyUsed
            result.weeklyReset = reset
        }
        guard let denied, denied >= result.reported else { return result }
        let nearShort = result.used >= 99 && denied < result.reset
        let nearWeek = (result.weeklyUsed ?? 0) >= 99 && denied < (result.weeklyReset ?? .distantPast)
        // A rounded 99% by itself, or two plausible windows, is inconclusive.
        if nearShort && !nearWeek && result.used < 100 {
            return QuotaReading(reported: denied, reset: result.reset, used: 100,
                                weeklyUsed: result.weeklyUsed, weeklyReset: result.weeklyReset)
        }
        if nearWeek && !nearShort && result.weeklyUsed != 100 {
            return QuotaReading(reported: denied, reset: result.reset, used: result.used,
                                weeklyUsed: 100, weeklyReset: result.weeklyReset)
        }
        return result
    }

    mutating func accept(_ sample: QuotaReading, now: Date) -> Bool {
        guard sample.reported <= now.addingTimeInterval(5) else { return false }
        var changed = false
        if sample.weeklyReset != nil, sample.reported >= (weekly?.reported ?? .distantPast) {
            weekly = sample
            changed = true
        }
        if sample.reported >= (latest?.reported ?? .distantPast) {
            latest = sample
            changed = true
        }
        return changed
    }

    mutating func consume(_ line: Data, decoder: RolloutDecoder, now: Date) -> Bool {
        let cutoff = now.addingTimeInterval(5)
        if let sample = decoder.quota(from: line) { return accept(sample, now: now) }
        if let date = decoder.usageLimitReached(from: line), date <= cutoff,
           date > (denied ?? .distantPast) {
            denied = date
            return true
        }
        return false
    }
}
