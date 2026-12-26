// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "CalmCore",
    platforms: [.macOS(.v13), .watchOS(.v10)],
    targets: [
        .target(name: "CalmCore", path: "Core"),
        .target(name: "CalmJournal", path: "Journal", exclude: ["HydrationReminderView.swift", "JournalView.swift"]),
        .testTarget(name: "CalmCoreTests", dependencies: ["CalmCore", "CalmJournal"], path: "Tests")
    ]
)
