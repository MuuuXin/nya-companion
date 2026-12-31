import Foundation

/// Follow the unrounded reading driving the ring. Only Beanbag handles rest.
enum QuotaMood: Equatable {
    case calm, tense, anxious, critical, exhausted

    init(_ display: QuotaDisplay?) {
        guard let used = display?.usage?.used else { self = .calm; return }
        switch used {
        case 100: self = .exhausted
        case 95..<100: self = .critical
        case 90..<95: self = .anxious
        case 85..<90: self = .tense
        default: self = .calm
        }
    }

    enum Look { case none, blink, ring }

    func look(at elapsed: TimeInterval, reduced: Bool, distracted: Bool = false) -> Look {
        guard !distracted, !reduced else { return .none }
        let period: TimeInterval
        switch self {
        case .calm, .exhausted: return .none
        case .tense: period = 14
        case .anxious: period = 6
        case .critical: period = 4
        }
        switch max(0, elapsed).truncatingRemainder(dividingBy: period) {
        case 0.96..<1.08, 1.68..<1.80: return .blink
        case 1.08..<1.68: return .ring
        case 2.16..<2.48 where self == .anxious: return .ring
        default: return .none
        }
    }

    struct Performance {
        private var mood = QuotaMood.calm
        private var start: TimeInterval = 0

        mutating func update(_ display: QuotaDisplay?, at now: TimeInterval) {
            let next = QuotaMood(display)
            guard mood != next else { return }
            mood = next
            start = now
        }

        func look(at now: TimeInterval, reduced: Bool, distracted: Bool = false) -> Look {
            mood.look(at: now - start, reduced: reduced, distracted: distracted)
        }
    }
}
