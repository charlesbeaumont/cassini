// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Cassini",
    platforms: [.macOS(.v26)],
    dependencies: [
        .package(url: "https://github.com/maam00/fujikit.git", from: "0.2.1"),
    ],
    targets: [
        .executableTarget(
            name: "Cassini",
            dependencies: [.product(name: "FujiKit", package: "fujikit")],
            exclude: ["Info.plist"]
        ),
        .testTarget(
            name: "CassiniTests",
            dependencies: ["Cassini", .product(name: "FujiKit", package: "fujikit")]
        ),
    ],
    swiftLanguageModes: [.v6]
)
