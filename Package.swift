// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "NyaCompanion",
    platforms: [.macOS(.v13)],
    products: [.executable(name: "NyaCompanion", targets: ["NyaCompanion"])],
    targets: [
        .executableTarget(name: "NyaCompanion", path: "src"),
        .testTarget(name: "NyaCompanionTests", dependencies: ["NyaCompanion"], path: "tests", exclude: ["fixtures"]),
    ]
)
