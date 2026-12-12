// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "Couchpad",
    platforms: [.macOS(.v13)],
    products: [
        .executable(name: "Couchpad", targets: ["Couchpad"])
    ],
    targets: [
        .target(name: "CouchpadCore", swiftSettings: [.swiftLanguageMode(.v5)]),
        .executableTarget(
            name: "Couchpad",
            dependencies: ["CouchpadCore"],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .testTarget(
            name: "CouchpadCoreTests",
            dependencies: ["CouchpadCore"],
            swiftSettings: [.swiftLanguageMode(.v5)]
        )
    ]
)
