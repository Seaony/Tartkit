// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "TartCore",
    platforms: [.macOS(.v26)],
    products: [
        .library(name: "TartCore", targets: ["TartCore"]),
        .executable(name: "TartkitRunMonitor", targets: ["TartkitRunMonitor"]),
    ],
    targets: [
        .target(name: "TartCore"),
        .executableTarget(name: "TartkitRunMonitor", dependencies: ["TartCore"]),
        .testTarget(name: "TartCoreTests", dependencies: ["TartCore", "TartkitRunMonitor"], exclude: ["Fixtures"]),
    ]
)
