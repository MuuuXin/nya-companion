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
    var sofaPats: URL { root.appendingPathComponent("sofa/sofa-pats.png") }

    func load() throws -> (art: PetArt, poses: PetPoseAtlas, sofa: BeanbagAtlas) {
        let art = try PetArt.load(atlas: atlas, timing: timing, dragAtlas: run)
        let poses = try PetPoseAtlas(url: poses, workURL: workPats, coffeeURL: coffee)
        let sofa = try BeanbagAtlas(url: sofa, patsURL: sofaPats)
        return (art, poses, sofa)
    }
}
