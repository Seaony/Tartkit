// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "TartCore",
    platforms: [.macOS(.v26)],
    products: [.library(name: "TartCore", targets: ["TartCore"])],
    targets: [.target(name: "TartCore"), .testTarget(name: "TartCoreTests", dependencies: ["TartCore"])]
)
