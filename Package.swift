// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "LostResponse",
    platforms: [.macOS(.v13), .iOS(.v16)],
    products: [
        .library(name: "Checkout", targets: ["Checkout"]),
        .executable(name: "order-client", targets: ["OrderClient"])
    ],
    targets: [
        .target(name: "Checkout"),
        .executableTarget(name: "OrderClient", dependencies: ["Checkout"]),
        .testTarget(name: "CheckoutTests", dependencies: ["Checkout"])
    ]
)
