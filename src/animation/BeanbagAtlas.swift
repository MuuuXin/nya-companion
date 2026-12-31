import CoreGraphics
import Foundation

struct BeanbagAtlas {
    let frames: [CGImage]
    let pats: [CGImage]
    let leap: [CGImage]

    // Columns run left to right. Both centre beats use the same relaxed smile.
    private static let columns = [2, 1, 0, 2, 3, 4]
    private static let width = 5

    init(url: URL, patsURL: URL, leapURL: URL) throws {
        leap = try PetArt.readCells(leapURL, rows: 2, columns: 3, scale: 1)
        frames = try PetArt.readCells(url, rows: 4, columns: 4, scale: 1)
        pats = try PetArt.readCells(patsURL, rows: Beanbag.Frame.patRows.count, columns: Self.width, scale: 1)
    }

    func image(_ frame: Beanbag.Frame, poses: PetPoseAtlas, pat: PetPat.Reaction? = nil) -> CGImage {
        if frame == .standing { return poses[PetPose(row: .petting, frame: 0)] }
        let index = frame.rawValue - Beanbag.Frame.pauseTyping.rawValue
        if leap.indices.contains(index) { return leap[index] }
        if let pat, let row = Beanbag.Frame.patRows.firstIndex(of: frame) {
            return pats[row * Self.width + Self.columns[pat.frame]]
        }
        return frames[frame.rawValue]
    }
}
