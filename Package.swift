// swift-tools-version: 6.2
// The transcriber (Sources/meetlint-listen.swift), built with SwiftPM for FluidAudio, which tells the other
// participants apart by voice (--voices). The window (Sources/meetlint.swift) is still built with swiftc alone.
// make build / make app / make dist run `swift build -c release --product meetlint-listen`.
import PackageDescription

let package = Package(
    name: "meetlint",
    platforms: [.macOS("26.0")],
    dependencies: [
        // Only the diarizer: the "Diarizer" trait leaves out FluidAudio's text-to-speech and text normalization.
        .package(url: "https://github.com/FluidInference/FluidAudio.git", exact: "0.18.7", traits: ["Diarizer"]),
    ],
    targets: [
        .executableTarget(
            name: "meetlint-listen",
            dependencies: [.product(name: "FluidAudio", package: "FluidAudio")],
            path: "Sources",
            exclude: ["meetlint.swift"],
            sources: ["meetlint-listen.swift"],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
    ]
)
