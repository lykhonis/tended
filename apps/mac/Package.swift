// swift-tools-version: 6.2

import PackageDescription

let strict: [SwiftSetting] = [.treatAllWarnings(as: .error)]

let package = Package(
  name: "Tracker",
  platforms: [.macOS("27.0")],
  products: [.executable(name: "TrackerAppMain", targets: ["TrackerAppMain"])],
  dependencies: [
    .package(url: "https://github.com/groue/GRDB.swift", exact: "7.12.1"),
    .package(url: "https://github.com/jpsim/Yams", exact: "6.4.1"),
  ],
  targets: [
    .target(name: "TrackerCore", swiftSettings: strict),
    .target(name: "TrackerFiles", swiftSettings: strict),
    .target(
      name: "TrackerStore",
      dependencies: ["TrackerCore", "TrackerFiles", .product(name: "GRDB", package: "GRDB.swift")],
      swiftSettings: strict
    ),
    .target(name: "TrackerCollect", dependencies: ["TrackerCore", "TrackerFiles"], swiftSettings: strict),
    .target(name: "TrackerSetup", dependencies: ["TrackerCore", "TrackerFiles"], swiftSettings: strict),
    .target(
      name: "TrackerConfig",
      dependencies: ["TrackerCore", "TrackerFiles", .product(name: "Yams", package: "Yams")],
      swiftSettings: strict
    ),
    .target(name: "TrackerReport", dependencies: ["TrackerCore"], swiftSettings: strict),
    .target(
      name: "TrackerApp",
      dependencies: [
        "TrackerCore", "TrackerStore", "TrackerCollect", "TrackerSetup", "TrackerConfig", "TrackerReport",
      ],
      swiftSettings: strict
    ),
    .executableTarget(
      name: "TrackerAppMain",
      dependencies: [
        "TrackerCore", "TrackerStore", "TrackerCollect", "TrackerSetup", "TrackerConfig", "TrackerReport",
        "TrackerApp",
      ],
      swiftSettings: strict
    ),
    .executableTarget(
      name: "TrackerDevTool",
      dependencies: ["TrackerCore", "TrackerStore", "TrackerCollect", "TrackerSetup"],
      swiftSettings: strict
    ),
    .executableTarget(
      name: "TrackerWindowProof",
      dependencies: ["TrackerCore", "TrackerCollect"],
      swiftSettings: strict
    ),
    .target(name: "TrackerTestSupport", swiftSettings: strict),
    .testTarget(
      name: "TrackerCoreTests",
      dependencies: ["TrackerCore", "TrackerTestSupport"],
      swiftSettings: strict
    ),
    .testTarget(
      name: "TrackerFilesTests",
      dependencies: ["TrackerFiles"],
      swiftSettings: strict
    ),
    .testTarget(
      name: "TrackerStoreTests",
      dependencies: ["TrackerStore", "TrackerTestSupport"],
      swiftSettings: strict
    ),
    .testTarget(
      name: "TrackerCollectTests",
      dependencies: ["TrackerCollect", "TrackerStore", "TrackerTestSupport"],
      swiftSettings: strict
    ),
    .testTarget(
      name: "TrackerSetupTests",
      dependencies: ["TrackerSetup", "TrackerTestSupport"],
      swiftSettings: strict
    ),
    .testTarget(
      name: "TrackerAppTests",
      dependencies: ["TrackerApp", "TrackerTestSupport"],
      swiftSettings: strict
    ),
    .testTarget(
      name: "TrackerConfigTests",
      dependencies: ["TrackerConfig", "TrackerStore", "TrackerTestSupport"],
      swiftSettings: strict
    ),
    .testTarget(
      name: "TrackerReportTests",
      dependencies: ["TrackerReport", "TrackerTestSupport"],
      swiftSettings: strict
    ),
    .testTarget(
      name: "TrackerDevToolTests",
      dependencies: ["TrackerDevTool", "TrackerStore", "TrackerTestSupport"],
      swiftSettings: strict
    ),
    .testTarget(
      name: "TrackerWindowProofTests",
      dependencies: ["TrackerWindowProof", "TrackerTestSupport"],
      swiftSettings: strict
    ),
    .testTarget(
      name: "TrackerTestSupportTests",
      dependencies: ["TrackerTestSupport"],
      swiftSettings: strict
    ),
  ]
)
