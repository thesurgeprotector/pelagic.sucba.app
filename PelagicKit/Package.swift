// swift-tools-version: 6.0
import PackageDescription

// PelagicKit holds everything that is not a view: models, calculations,
// parsers, services and sync. App targets (iPhone now; iPad, Mac and Watch
// later) stay thin and import this package.
let package = Package(
    name: "PelagicKit",
    platforms: [
        .iOS(.v18),
        .macOS(.v15),
        .watchOS(.v11),
    ],
    products: [
        .library(name: "PelagicKit", targets: ["PelagicKit"]),
    ],
    targets: [
        .target(
            name: "PelagicKit",
            // Subdivisions.json: state/province lists from Unicode CLDR
            // (Unicode License v3, notice in CLDR-LICENSE.txt).
            resources: [.process("Resources")]
        ),
        .testTarget(name: "PelagicKitTests", dependencies: ["PelagicKit"]),
    ]
)
