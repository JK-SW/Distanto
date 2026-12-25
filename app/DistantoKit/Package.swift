// swift-tools-version: 6.2
// Application logic of Distanto without any UI, so it can be unit tested with `swift test`.
import PackageDescription

let strict: [SwiftSetting] = [
    .treatAllWarnings(as: .error),
    .enableUpcomingFeature("ExistentialAny"),
    .enableUpcomingFeature("InternalImportsByDefault"),
]

// CryptoKit is only on Apple platforms; elsewhere swift-crypto provides the same API (on Apple it
// would just re-export CryptoKit, so macOS keeps no extra dependency).
#if os(Linux)
    let packageDependencies: [Package.Dependency] = [
        .package(url: "https://github.com/apple/swift-crypto.git", exact: "5.2.0"),
        // swift-crypto's own dependency, pinned too (no Package.resolved is kept).
        .package(url: "https://github.com/apple/swift-asn1.git", exact: "1.7.6"),
        // The card's certificates (no system certificate store reads them, as on macOS).
        .package(url: "https://github.com/apple/swift-certificates.git", exact: "1.21.2"),
    ]
    let kitDependencies: [Target.Dependency] = [
        "CPKCS11", "CSystem", "CCurl", .product(name: "Crypto", package: "swift-crypto"),
        .product(name: "SwiftASN1", package: "swift-asn1"), .product(name: "X509", package: "swift-certificates"),
    ]
    let testDependencies: [Target.Dependency] = [
        "DistantoKit", .product(name: "Crypto", package: "swift-crypto"),
        .product(name: "SwiftASN1", package: "swift-asn1"), .product(name: "X509", package: "swift-certificates"),
    ]
    // HTTP requests with libcurl (`LinuxHTTP`).
    let platformTargets: [Target] = [.target(name: "CCurl", linkerSettings: [.linkedLibrary("curl")])]
#else
    let packageDependencies: [Package.Dependency] = []
    let kitDependencies: [Target.Dependency] = ["CPKCS11"]
    let testDependencies: [Target.Dependency] = ["DistantoKit"]
    let platformTargets: [Target] = []
#endif

let package = Package(
    name: "DistantoKit",
    defaultLocalization: "en",
    platforms: [.macOS(.v15)],
    products: [
        .library(name: "DistantoKit", targets: ["DistantoKit"])
    ],
    dependencies: packageDependencies,
    targets: [
        // Minimal PKCS#11 access (public domain pkcs11.h) to check a card without a PIN.
        .target(
            name: "CPKCS11", linkerSettings: [.linkedFramework("PCSC", .when(platforms: [.macOS]))]),
        // System calls the platform module does not offer (the access control lists on Linux).
        .target(name: "CSystem"),
        .target(name: "DistantoKit", dependencies: kitDependencies, swiftSettings: strict),
        .testTarget(
            name: "DistantoKitTests", dependencies: testDependencies, exclude: ["Fixtures"], swiftSettings: strict),
    ] + platformTargets,
    swiftLanguageModes: [.v6]
)
