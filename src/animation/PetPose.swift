import Foundation
import CoreGraphics

/// Head direction comes from the mouse. The running animation owns the typing beat.
struct PetPose: Equatable {
    enum Row: Int, CaseIterable { case petting, dozing, typingPet }
    // Row order matches work-tilt.cjs. A small stroke stops at the first step.
    enum Lean: Int, CaseIterable { case center, slightLeft, left, slightRight, right }
    let row: Row
    let frame: Int
    var lean: Lean = .center

    static func doze(at elapsed: TimeInterval, reduced: Bool) -> PetPose {
        if reduced { return PetPose(row: .dozing, frame: 1) }
        let t = max(0, elapsed).truncatingRemainder(dividingBy: 12)
        // Brief deep nod and a slower recovery between two shallow breaths.
        let index: Int
        switch t {
        case ..<0.7: index = 0
        case ..<2.1: index = 1
        case ..<3.8: index = 2
        case ..<4.23: index = 3
        case ..<4.65: index = 4
        case ..<5.3: index = 1
        case ..<6.8: index = 5
        case ..<8.2: index = 1
        case ..<9.7: index = 2
        case ..<10.6: index = 4
        case ..<11.4: index = 1
        default: index = 0
        }
        return PetPose(row: .dozing, frame: index)
    }

    static func choose(pat: PetPat.Reaction?, sleep: TimeInterval?, working: Bool,
                       typingFrame: Int, reduced: Bool) -> PetPose? {
        if let sleep { return doze(at: sleep, reduced: reduced) }
        guard let pat else { return nil }
        if !working { return PetPose(row: .petting, frame: reduced ? 0 : pat.frame) }
        let direction: Lean
        switch reduced ? 0 : pat.frame {
        case 1: direction = .slightLeft
        case 2: direction = .left
        case 4: direction = .slightRight
        case 5: direction = .right
        default: direction = .center
        }
        return PetPose(row: .typingPet, frame: reduced ? 0 : typingFrame, lean: direction)
    }
}

struct PetPoseAtlas {
    let frames: [CGImage]
    let work: [CGImage]
    let puzzled: [CGImage]
    let coffee: [CGImage]
    // The six original beats use four distinct hand drawings in each head direction.
    private static let hands = [0, 1, 2, 0, 3, 0]

    init(url: URL, workURL: URL, coffeeURL: URL) throws {
        frames = try PetArt.readCells(url, rows: 2, columns: 6, scale: 1)
        let desk = try PetArt.readCells(workURL, rows: PetPose.Lean.allCases.count + 1, columns: 4, scale: 2)
        work = Array(desk.dropLast(4))
        puzzled = Array(desk.suffix(4))
        coffee = try PetArt.readCells(coffeeURL, rows: 2, columns: 6, scale: 1)
    }

    subscript(_ pose: PetPose) -> CGImage {
        switch pose.row {
        case .typingPet: return work[pose.lean.rawValue * 4 + Self.hands[pose.frame]]
        case .petting, .dozing: return frames[pose.row.rawValue * 6 + pose.frame]
        }
    }

    /// Steam runs across two typing cycles, including during a pat.
    func coffeeImage(typingFrame: Int, cycle: Int, reduced: Bool) -> CGImage {
        coffee[reduced ? 0 : (cycle % 2) * 6 + typingFrame]
    }
}
