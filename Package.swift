// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "CommandTab",
    platforms: [.macOS(.v13)],
    products: [.executable(name: "CommandTab", targets: ["CommandTab"])],
    targets: [.executableTarget(name: "CommandTab")]
)
