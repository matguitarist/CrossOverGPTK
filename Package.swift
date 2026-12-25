// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "CrossOverGPTK",
    platforms: [.macOS(.v26)],
    products: [
        // The engine alone, with no UI, for another app (Hangar) to use.
        .library(name: "GPTKKit", targets: ["GPTKKit"]),
    ],
    dependencies: [
        // Sparkle updates, the language picker and window behavior, shared by my Mac apps. Brings Sparkle.
        .package(url: "https://github.com/matguitarist/AppShellKit", from: "0.5.0"),
        // The Log window's viewer, shared by my Mac apps.
        .package(url: "https://github.com/matguitarist/LogKit", from: "0.8.0"),
        // The self-test's and snapshots' plumbing, shared by my Mac apps.
        .package(url: "https://github.com/matguitarist/AppTestKit", from: "0.4.0"),
        // Runs diskutil and hdiutil, and lists the processes running on this Mac.
        .package(url: "https://github.com/matguitarist/ProcessKit", from: "0.5.0"),
    ],
    targets: [
        // Finds, imports, installs and restores D3DMetal. No SwiftUI and no app settings: everything it
        // needs comes in through GPTKConfiguration.
        .target(name: "GPTKKit", dependencies: [.product(name: "ProcessKit", package: "ProcessKit")]),
        .executableTarget(
            name: "CrossOverGPTK",
            dependencies: ["GPTKKit",
                           .product(name: "AppShellDesign", package: "AppShellKit"),
                           .product(name: "AppShellUpdates", package: "AppShellKit"),
                           .product(name: "LogKitUI", package: "LogKit"),
                           .product(name: "AppTestKit", package: "AppTestKit"),
                           .product(name: "ProcessKit", package: "ProcessKit")],
            // App code runs on the main thread unless you say otherwise.
            swiftSettings: [.defaultIsolation(MainActor.self)],
            // Sparkle.framework sits in Contents/Frameworks (build.sh copies it).
            linkerSettings: [.unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"])]
        ),
        .testTarget(name: "GPTKKitTests", dependencies: ["GPTKKit"]),
    ]
)
