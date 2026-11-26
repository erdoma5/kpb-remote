// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "KPBRemote",
    platforms: [.macOS(.v14)],
    dependencies: [
        .package(url: "https://github.com/livekit/webrtc-xcframework.git", exact: "150.7871.02")
    ],
    targets: [
        .executableTarget(
            name: "KPBRemote",
            dependencies: [.product(name: "LiveKitWebRTC", package: "webrtc-xcframework")],
            linkerSettings: [.unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"])]
        ),
        .testTarget(
            name: "KPBRemoteTests",
            dependencies: ["KPBRemote"]
        )
    ]
)
