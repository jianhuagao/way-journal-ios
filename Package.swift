// swift-tools-version: 6.0
import PackageDescription

let package = Package(
  name: "WayJournalCore",
  platforms: [.macOS(.v14)],
  targets: [
    .target(name: "WayJournal", path: "WayJournal/Core"),
    .testTarget(name: "WayJournalTests", dependencies: ["WayJournal"], path: "WayJournalTests")
  ],
  swiftLanguageModes: [.v5]
)
