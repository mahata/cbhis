// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "cbhis",
    platforms: [.macOS(.v13)],
    products: [.executable(name: "cbhis", targets: ["cbhis"])],
    targets: [
        .target(name: "ClipboardCore"),
        .executableTarget(name: "cbhis", dependencies: ["ClipboardCore"]),
        .testTarget(name: "cbhisTests", dependencies: ["ClipboardCore"])
    ]
)
