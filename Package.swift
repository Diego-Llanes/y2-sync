// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "Y2Sync",
    platforms: [.macOS(.v14)],
    targets: [
        .systemLibrary(name: "CTagLib", path: "Sources/CTagLib", pkgConfig: "taglib_c"),
        .systemLibrary(name: "CLibMTP", path: "Sources/CLibMTP", pkgConfig: "libmtp"),
        .target(name: "Y2MTP", dependencies: ["CLibMTP"], path: "Sources/Y2MTP"),
        .executableTarget(name: "Y2Sync", dependencies: ["CTagLib", "Y2MTP"], path: "Sources/Y2Sync"),
    ],
    swiftLanguageVersions: [.v5]
)
