// swift-tools-version: 6.2
// The Linux app: GTK 4 and libadwaita through their C API, without other dependencies (decided
// 2026-11-29), and the smart card readers through pcsc-lite. Everything it shows and does comes
// from DistantoKit; this package only draws it and supplies the platform (`AppPlatform.linux`).
// Builds on Linux only.
import PackageDescription

let strict: [SwiftSetting] = [
    .treatAllWarnings(as: .error),
    .enableUpcomingFeature("ExistentialAny"),
    .enableUpcomingFeature("InternalImportsByDefault"),
]

let package = Package(
    name: "DistantoLinux",
    products: [
        .executable(name: "distanto", targets: ["DistantoLinux"]),
        // The menu entry, description and icon for the packages (scripts/stage-linux.sh).
        .executable(name: "distanto-desktop-files", targets: ["DesktopFilesTool"]),
    ],
    dependencies: [.package(path: "../DistantoKit")],
    targets: [
        .systemLibrary(name: "CAdw", pkgConfig: "libadwaita-1", providers: [.apt(["libadwaita-1-dev"])]),
        .systemLibrary(name: "CPCSC", pkgConfig: "libpcsclite", providers: [.apt(["libpcsclite-dev"])]),
        .executableTarget(
            name: "DistantoLinux",
            dependencies: ["CAdw", "CPCSC", .product(name: "DistantoKit", package: "DistantoKit")],
            swiftSettings: strict),
        .executableTarget(
            name: "DesktopFilesTool", dependencies: [.product(name: "DistantoKit", package: "DistantoKit")],
            swiftSettings: strict),
        // Without GTK running: what the app decides itself (paths, styles, the log).
        .testTarget(name: "DistantoLinuxTests", dependencies: ["DistantoLinux"], swiftSettings: strict),
    ],
    swiftLanguageModes: [.v6]
)
