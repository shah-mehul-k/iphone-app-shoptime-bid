// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "ShopTimeBidKit",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "ShopTimeBidKit", targets: ["ShopTimeBidKit"])
    ],
    targets: [
        .target(name: "ShopTimeBidKit"),
        .testTarget(name: "ShopTimeBidKitTests", dependencies: ["ShopTimeBidKit"])
    ]
)
