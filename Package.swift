// swift-tools-version: 6.4

import PackageDescription

let strict: [SwiftSetting] = [
  .enableUpcomingFeature("ExistentialAny"),
  .enableUpcomingFeature("ImmutableWeakCaptures"),
  .enableUpcomingFeature("InferIsolatedConformances"),
  .enableUpcomingFeature("InternalImportsByDefault"),
  .enableUpcomingFeature("MemberImportVisibility"),
  .enableUpcomingFeature("NonisolatedNonsendingByDefault"),
  .strictMemorySafety(),
  .treatAllWarnings(as: .error),
  .treatWarning("StrictLanguageFeatures", as: .error),
]

let package = Package(
  name: "CalendarMirror",
  platforms: [.macOS(.v27)],
  targets: [
    .executableTarget(
      name: "CalendarMirror",
      swiftSettings: strict + [.treatWarning("UntypedThrows", as: .error)]
    ),
    .testTarget(
      name: "CalendarMirrorTests",
      dependencies: ["CalendarMirror"],
      swiftSettings: strict
    ),
  ]
)
