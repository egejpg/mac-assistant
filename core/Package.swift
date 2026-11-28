// swift-tools-version:5.9
// AssistantCore: uygulamanın platformdan bağımsız mantığı. Yalnızca Foundation kullanır,
// böylece Windows'ta da derlenip test edilebilir. AppKit/SwiftUI buraya GİRMEZ.
import PackageDescription

let package = Package(
    name: "AssistantCore",
    platforms: [.macOS(.v13)],
    products: [
        .library(name: "AssistantCore", targets: ["AssistantCore"]),
    ],
    targets: [
        .target(name: "AssistantCore"),
        .testTarget(name: "AssistantCoreTests", dependencies: ["AssistantCore"]),
    ]
)
