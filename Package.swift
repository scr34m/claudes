// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "Claudes",
    platforms: [.macOS(.v14)],
    dependencies: [
        .package(url: "https://github.com/migueldeicaza/SwiftTerm", from: "1.2.0")
    ],
    targets: [
        .executableTarget(
            name: "Claudes",
            dependencies: ["SwiftTerm"],
            swiftSettings: [.swiftLanguageMode(.v5)]
        )
    ]
)
