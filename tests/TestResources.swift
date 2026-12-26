import Foundation
@testable import NyaCompanion

enum TestResources {
    private static let tests = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
    static let builtIn = PetResources(root: tests.deletingLastPathComponent().appendingPathComponent("resources"))
    static let standard = tests.appendingPathComponent("fixtures/spritesheet-standard.png")
}
