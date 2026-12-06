// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "NRD7zip",
    platforms: [.macOS(.v13)],
    products: [
        .executable(name: "NRD7zip", targets: ["NRD7zipApp"])
    ],
    targets: [
        .executableTarget(name: "NRD7zipApp"),
        .testTarget(name: "NRD7zipAppTests", dependencies: ["NRD7zipApp"])
    ]
)
