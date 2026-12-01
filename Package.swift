// swift-tools-version: 6.2
import PackageDescription

let mainActor: [SwiftSetting] = [.defaultIsolation(MainActor.self)]

let package = Package(
    name: "Parley",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "Parley", swiftSettings: mainActor),
        .testTarget(name: "ParleyTests", dependencies: ["Parley"], swiftSettings: mainActor),
    ]
)
