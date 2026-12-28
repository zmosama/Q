// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "Q",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "CSensors", linkerSettings: [.linkedFramework("IOKit")]),
        .target(name: "QCore", dependencies: ["CSensors"],
                linkerSettings: [.linkedFramework("SystemConfiguration"), .linkedFramework("CoreWLAN")]),
        .executableTarget(name: "Q", dependencies: ["QCore"]),
        .testTarget(name: "QCoreTests", dependencies: ["QCore"]),
    ]
)
