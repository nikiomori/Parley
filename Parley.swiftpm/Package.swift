// swift-tools-version: 6.2
// The iPad app. Xcode builds a package as an app only from a .swiftpm folder, so this one sits beside the
// Mac package and compiles the same sources through the Sources link. Open this folder in Xcode to run it.
import AppleProductTypes
import PackageDescription

let package = Package(
    name: "Parley",
    platforms: [.iOS("17.4")],
    products: [
        .iOSApplication(
            name: "Parley",
            targets: ["Parley"],
            bundleIdentifier: "dev.parley.Parley",
            displayVersion: "0.1.0",
            bundleVersion: "1",
            appIcon: .placeholder(icon: .chatMessage),
            accentColor: .presetColor(.orange),
            supportedDeviceFamilies: [.pad],
            supportedInterfaceOrientations: [.portrait, .portraitUpsideDown, .landscapeLeft, .landscapeRight],
            capabilities: [
                // Plain http:// to a model server on your network, as on the Mac (see scripts/build-app.sh).
                .appTransportSecurity(configuration: .init(allowsLocalNetworking: true)),
                .localNetwork(purposeString: "Parley reaches the model server you set up on your network."),
            ]
        ),
    ],
    targets: [.executableTarget(name: "Parley", swiftSettings: [.defaultIsolation(MainActor.self)])]
)
