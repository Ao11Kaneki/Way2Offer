// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Way2Offer",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "Way2Offer", targets: ["Way2Offer"])],
    targets: [
        .executableTarget(name: "Way2Offer", path: "Sources/Way2Offer", resources: [.copy("Resources/InterviewAgent"), .copy("Resources/WebAssets")]),
        .testTarget(name: "Way2OfferTests", dependencies: ["Way2Offer"])
    ]
)
