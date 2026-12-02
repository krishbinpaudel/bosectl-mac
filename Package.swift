// swift-tools-version: 6.2
//
// bosectl is layered; dependencies point strictly downward:
//
//   bosectl (exe) ─▶ BosectlCore ─▶ BoseKit ─▶ BoseTransport ─▶ BMAP
//                              └──────▶ BoseSystem ─▶ BoseKit
//   bose-probe (exe) ─▶ BoseKit, BoseSystem
//
import PackageDescription

let strict: [SwiftSetting] = [.swiftLanguageMode(.v6)]

let package = Package(
    name: "bosectl",
    platforms: [.macOS(.v26)],
    products: [
        .executable(name: "bosectl", targets: ["bosectl"]),
        .executable(name: "bose-probe", targets: ["bose-probe"]),
    ],
    targets: [
        // Pure protocol: values, codec, framing. Foundation only.
        .target(name: "BMAP", swiftSettings: strict),

        // Byte channels (RFCOMM) and request/response correlation.
        .target(
            name: "BoseTransport",
            dependencies: ["BMAP"],
            swiftSettings: strict,
            linkerSettings: [.linkedFramework("IOBluetooth")]
        ),

        // Device session, capabilities, features, product profiles, policies.
        .target(name: "BoseKit", dependencies: ["BMAP", "BoseTransport"], swiftSettings: strict),

        // macOS integration: Bluetooth discovery, CoreAudio, preferences, logging.
        .target(
            name: "BoseSystem",
            dependencies: ["BMAP", "BoseTransport", "BoseKit"],
            swiftSettings: strict,
            linkerSettings: [
                .linkedFramework("IOBluetooth"),
                .linkedFramework("CoreAudio"),
                .linkedFramework("ServiceManagement"),
                .linkedFramework("Carbon"),
            ]
        ),

        // App logic and SwiftUI views (testable library).
        .target(
            name: "BosectlCore",
            dependencies: ["BMAP", "BoseTransport", "BoseKit", "BoseSystem"],
            swiftSettings: strict,
            linkerSettings: [.linkedFramework("CoreBluetooth")]
        ),

        // App shell: NSApplication, status item, popover hosting.
        .executableTarget(name: "bosectl", dependencies: ["BosectlCore"], swiftSettings: strict),

        // Read-only hardware exploration tool.
        .executableTarget(name: "bose-probe", dependencies: ["BMAP", "BoseTransport", "BoseKit", "BoseSystem"], swiftSettings: strict),

        .testTarget(name: "BMAPTests", dependencies: ["BMAP"], swiftSettings: strict),
        .testTarget(name: "BoseTransportTests", dependencies: ["BMAP", "BoseTransport"], swiftSettings: strict),
        .testTarget(name: "BoseKitTests", dependencies: ["BMAP", "BoseTransport", "BoseKit"], swiftSettings: strict),
        .testTarget(name: "BoseSystemTests", dependencies: ["BMAP", "BoseKit", "BoseSystem"], swiftSettings: strict),
        .testTarget(name: "BosectlTests", dependencies: ["BMAP", "BoseTransport", "BoseKit", "BoseSystem", "BosectlCore"], swiftSettings: strict),
    ]
)
