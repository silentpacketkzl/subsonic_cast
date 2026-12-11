// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "SubMusic",
    platforms: [
        .iOS(.v16)
    ],
    products: [
        .library(
            name: "SubMusic",
            targets: ["SubMusic"]
        )
    ],
    targets: [
        .target(
            name: "SubMusic",
            path: "SubMusic"
        )
    ]
)
