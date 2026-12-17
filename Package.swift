// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Mot",
    platforms: [.macOS(.v15)],
    products: [
        .executable(name: "Mot", targets: ["Mot"]),
        .executable(name: "motctl", targets: ["motctl"]),
    ],
    targets: [
        // Pure logic: MDict parsing, indexing, lookup, morphology. No AppKit.
        .target(name: "MotCore", linkerSettings: [.linkedLibrary("sqlite3")]),
        // AppKit/WebKit/Vision pieces shared by the app and the CLI test harness.
        // Speex decoder for dictionary recordings (.spx), on the static Xiph libraries in Vendor/xiph.
        .target(name: "CSpeex",
                cSettings: [.headerSearchPath("../../Vendor/xiph/include")],
                linkerSettings: [.unsafeFlags(["-L\(Context.packageDirectory)/Vendor/xiph/lib"]),
                                 .linkedLibrary("speex"), .linkedLibrary("ogg")]),
        .target(name: "MotKit", dependencies: ["MotCore", "CSpeex"]),
        .executableTarget(name: "Mot", dependencies: ["MotCore", "MotKit"]),
        .executableTarget(name: "motctl", dependencies: ["MotCore", "MotKit"]),
    ],
    swiftLanguageModes: [.v5]
)
