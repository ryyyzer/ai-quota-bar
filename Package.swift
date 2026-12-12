// swift-tools-version: 6.1
import PackageDescription

let package = Package(
    name: "AIQuotaBar",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "AIQuotaBar", targets: ["AIQuotaBar"])],
    targets: [
        .target(name: "AIQuotaCore"),
        .executableTarget(name: "AIQuotaBar", dependencies: ["AIQuotaCore"]),
        .testTarget(name: "AIQuotaCoreTests", dependencies: ["AIQuotaCore"])
    ]
)
