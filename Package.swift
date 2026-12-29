// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "WalnutCalendar",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "WalnutCalendar", resources: [.copy("Resources/Walnut.png")]),
        .testTarget(name: "WalnutCalendarTests", dependencies: ["WalnutCalendar"])
    ]
)
