// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Cassini",
    platforms: [.macOS(.v15)],
    dependencies: [
        .package(url: "https://github.com/maam00/fujikit.git", from: "0.2.1"),
    ],
    targets: [
        .executableTarget(
            name: "Cassini",
            dependencies: [.product(name: "FujiKit", package: "fujikit")],
            exclude: ["Info.plist"]
        ),
    ],
    swiftLanguageModes: [.v6]
)
