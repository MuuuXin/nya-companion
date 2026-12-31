import CoreGraphics
import Foundation

/// The checkout and the installed application use the same paths beneath their resource root.
struct PetResources {
    let root: URL

    static let bundled = PetResources(root: Bundle.main.resourceURL ?? Bundle.main.bundleURL)

    var atlas: URL { root.appendingPathComponent("animations/spritesheet.png") }
    var timing: URL { root.appendingPathComponent("animations/animations.json") }
    var run: URL { root.appendingPathComponent("animations/drag-run.png") }
    var poses: URL { root.appendingPathComponent("animations/poses.png") }
    var workPats: URL { root.appendingPathComponent("animations/work-pats.png") }
    var coffee: URL { root.appendingPathComponent("animations/coffee.png") }
    var sofa: URL { root.appendingPathComponent("sofa/sofa.png") }
    var sofaLeap: URL { root.appendingPathComponent("sofa/leap.png") }
    var sofaPats: URL { root.appendingPathComponent("sofa/sofa-pats.png") }

    func loadQuotaLooks() throws -> [CGImage] {
        try PetArt.readCells(root.appendingPathComponent("animations/quota-looks.png"), rows: 1, columns: 2, scale: 1)
    }

    func loadHelpers() throws -> [CGImage] {
        let poses = try PetArt.readCells(root.appendingPathComponent("animations/helpers.png"), rows: 2, columns: 2, scale: 1)
        let trot = try PetArt.readCells(root.appendingPathComponent("animations/helper-trot.png"),
                                       rows: Helpers.motionRows, columns: Helpers.strideFrames, scale: 1)
        return poses + trot
    }

    func load() throws -> (art: PetArt, poses: PetPoseAtlas, sofa: BeanbagAtlas) {
        let art = try PetArt.load(atlas: atlas, timing: timing, dragAtlas: run)
        let poses = try PetPoseAtlas(url: poses, workURL: workPats, coffeeURL: coffee)
        let sofa = try BeanbagAtlas(url: sofa, patsURL: sofaPats, leapURL: sofaLeap)
        return (art, poses, sofa)
    }
}
