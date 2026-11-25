// swift-tools-version: 5.9
import Foundation
import PackageDescription

// The Kit follows the switch of flare-core-apple-update-ui, which depends on it too: two sources of one package
// would link two FlareIMUI. A path dependency's package name is its directory name, a url's the repository's.
let usePublishedKit = ProcessInfo.processInfo.environment["FLARE_USE_PUBLISHED_KIT"] == "true"

let kitDependency: Package.Dependency = usePublishedKit
    ? .package(url: "https://github.com/flare-im/flare-im-design.git", from: "1.0.9")
    : .package(path: "../../../flare-im-design/packages/ios-im-ui")

let kitPackageName = usePublishedKit ? "flare-im-design" : "ios-im-ui"

let package = Package(
    name: "FlareImCoreApp",
    defaultLocalization: "en",
    platforms: [.iOS(.v16), .macOS(.v13)],
    products: [
        .library(name: "FlareImCoreApp", targets: ["FlareImCoreApp"]),
        .executable(name: "FlareImCoreAppRunner", targets: ["FlareImCoreAppRunner"]),
    ],
    dependencies: [
        .package(path: "../../../flare-im-client-runtime/packages/keepalive/flare-core-ios-keepalive"),
        .package(path: "../../../flare-im-core-sdk/packages/flare-core-apple-sdk"),
        .package(path: "../../../flare-im-client-runtime/packages/update/flare-core-apple-update"),
        .package(path: "../../../flare-im-client-runtime/packages/push/flare-core-ios-push"),
        kitDependency,
    ],
    targets: [
        .target(
            name: "FlareImCoreApp",
            dependencies: [
                .product(name: "FlareCoreIOSKeepAlive", package: "flare-core-ios-keepalive"),
                .product(name: "FlareCoreAppleSDK", package: "flare-core-apple-sdk"),
                .product(name: "FlarePlatformUpdate", package: "flare-core-apple-update"),
                .product(name: "FlarePlatformPush", package: "flare-core-ios-push"),
                .product(name: "FlareUpdateUI", package: "flare-core-apple-update"),
                .product(name: "FlareCorePushBridge", package: "flare-core-ios-push"),
                .product(name: "FlareCoreUpdateBridge", package: "flare-core-apple-update"),
                .product(name: "FlareIMUI", package: kitPackageName),
            ],
            path: "Sources/FlareImCoreApp"
        ),
        .executableTarget(
            name: "FlareImCoreAppRunner",
            dependencies: ["FlareImCoreApp"],
            path: "Sources/FlareImCoreAppRunner",
            resources: [.process("Localizable.xcstrings")]
        ),
        .testTarget(
            name: "FlareImCoreAppTests",
            dependencies: [
                "FlareImCoreApp",
                .product(name: "FlareCoreAppleSDK", package: "flare-core-apple-sdk"),
            ],
            path: "Tests/FlareImCoreAppTests"
        ),
    ]
)
