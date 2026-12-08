// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "MyMeetsMac",
    platforms: [
        .macOS(.v13)
    ],
    targets: [
        .executableTarget(
            name: "MyMeetsMac",
            path: "Sources/MyMeetsMac",
            resources: [
                .copy("Resources/Assets"),
                .copy("Resources/Template")
            ]
        )
    ]
)
