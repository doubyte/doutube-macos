// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "DouTube",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "DouTube", targets: ["Frame"])],
    targets: [
        .target(name: "FrameCore"),
        .executableTarget(name: "Frame", dependencies: ["FrameCore"], resources: [.copy("Web"), .copy("Brand")]),
        .executableTarget(name: "FrameCoreChecks", dependencies: ["FrameCore"], path: "Tests/FrameCoreChecks")
    ]
)
