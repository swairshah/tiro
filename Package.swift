// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "Tiro",
    platforms: [.macOS("26.0")],
    targets: [
        // what a note is, where it lives, how it's found: no appkit, unit-tested, and shared by
        // the app and the command line so both see the same library.
        .target(name: "TiroCore", path: "sources/core", linkerSettings: [.linkedLibrary("sqlite3")]),
        // "TiroApp" and not "Tiro": on a case-insensitive disk that would be the cli's own name.
        .executableTarget(name: "TiroApp", dependencies: ["TiroCore"], path: "sources/app"),
        .executableTarget(name: "tiro", dependencies: ["TiroCore"], path: "sources/cli"),
        .testTarget(name: "TiroCoreTests", dependencies: ["TiroCore"], path: "tests/core"),
    ]
)
