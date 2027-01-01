// swift-tools-version:@TOOLS_VERSION@
import PackageDescription

// The server. Its executable product, @PRODUCT@, runs it: the Dockerfile
// builds it, and `make server serve` runs it on this Mac.
let package = Package(
    name: @PRODUCT@,
    platforms: [.macOS(.v13)],
    products: [
        .executable(name: @PRODUCT@, targets: ["App"]),
    ],
    dependencies: [
        .package(url: "https://github.com/vapor/vapor.git", from: "4.115.0"),
    ],
    targets: [
        .executableTarget(
            name: "App",
            dependencies: [.product(name: "Vapor", package: "vapor")]
        ),
        .testTarget(
            name: "AppTests",
            dependencies: [
                .target(name: "App"),
                .product(name: "XCTVapor", package: "vapor"),
            ]
        ),
    ]
)
