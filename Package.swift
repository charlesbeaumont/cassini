// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Cassini",
    platforms: [.macOS(.v26)],
    dependencies: [
        .package(url: "https://github.com/maam00/fujikit.git", exact: "0.9.0"),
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
