// swift-tools-version: 6.2
import Foundation
import PackageDescription

struct BuildChannel: Decodable {
    let includesUpdater: Bool
    let includesPreviews: Bool
}
let packageDirectory = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
let channelFile = packageDirectory.appendingPathComponent("Sources/AvesdEnvironment/channels.json")
let channels = try JSONDecoder().decode([String: BuildChannel].self, from: Data(contentsOf: channelFile))
let selectedChannel = Context.environment["AVESD_BUILD_CHANNEL"] ?? "local"
guard let channel = channels[selectedChannel] else { fatalError("Unknown macOS channel '\(selectedChannel)'") }
let rustLibraryDirectory = packageDirectory.appendingPathComponent(".build/rust").appendingPathComponent(selectedChannel).path
let localPreviewSettings: [SwiftSetting] = channel.includesPreviews
    ? [.define("AVESD_LOCAL_PREVIEWS"), .unsafeFlags(["-Xcc", "-DAVESD_LOCAL_PREVIEWS"])] : []
let updaterTargets: [Target] = channel.includesUpdater ? [
    .binaryTarget(
        name: "Sparkle",
        url: "https://github.com/sparkle-project/Sparkle/releases/download/2.10.1/Sparkle-for-Swift-Package-Manager.zip",
        checksum: "4c2e48a3e50ebcc2c88a58a4c7264a1a99c3c31857ce754357afb9cdb323022a"
    )
] : []

let package = Package(
    name: "AvesdOverlay",
    defaultLocalization: "en",
    platforms: [.macOS(.v13)],
    products: [.executable(name: "avesd-mcp", targets: ["AvesdMCP"])],
    dependencies: [.package(url: "https://github.com/PostHog/posthog-ios.git", exact: "4.1.3")],
    targets: updaterTargets + [
        .plugin(name: "CompileLocalizations", capability: .buildTool()),
        .target(name: "AvesdEnvironment", resources: [.embedInCode("channels.json")], plugins: ["CompileLocalizations"]),
        .executableTarget(name: "AvesdMCP", dependencies: ["AvesdEnvironment"]),
        .systemLibrary(name: "CAvesdCore"),
        .executableTarget(
            name: "AvesdOverlay",
            dependencies: ["AvesdEnvironment", "CAvesdCore", .product(name: "PostHog", package: "posthog-ios")]
                + (channel.includesUpdater ? ["Sparkle"] : []),
            resources: [.copy("Fonts")],
            swiftSettings: localPreviewSettings,
            linkerSettings: [
                .unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@loader_path/../Frameworks"]),
                .unsafeFlags(["-L", "\(rustLibraryDirectory)/debug", "-Xlinker", "-rpath", "-Xlinker",
                              "@loader_path/../../rust/\(selectedChannel)/debug", "-Xlinker", "-rpath", "-Xlinker",
                              "@loader_path/../../../rust/\(selectedChannel)/debug"], .when(configuration: .debug)),
                .unsafeFlags(["-L", "\(rustLibraryDirectory)/release"], .when(configuration: .release))
            ]
        ),
        .testTarget(
            name: "AvesdOverlayTests",
            dependencies: ["AvesdEnvironment", "AvesdOverlay", .product(name: "PostHog", package: "posthog-ios")],
            swiftSettings: localPreviewSettings,
            linkerSettings: [
                .unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "\(rustLibraryDirectory)/debug"], .when(configuration: .debug)),
                .unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "\(rustLibraryDirectory)/release"], .when(configuration: .release))
            ]
        )
    ]
)
