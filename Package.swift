// swift-tools-version:5.5
import PackageDescription

let package = Package(
    name: "CrewBar",
    platforms: [
        .macOS(.v12)
    ],
    targets: [
        .executableTarget(
            name: "CrewBar",
            path: "Sources/CrewBar"
        )
    ]
)
