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
    dependencies: [
        // Supabase client: Auth, PostgREST (database) and Storage. Approved
        // by Serge on 2026-12-06. Stay on 2.x until 3.0 is stable.
        .package(url: "https://github.com/supabase/supabase-swift.git", from: "2.55.0"),
    ],
    targets: [
        .target(
            name: "PelagicKit",
            dependencies: [.product(name: "Supabase", package: "supabase-swift")],
            // Subdivisions.json: state/province lists from Unicode CLDR
            // (Unicode License v3, notice in CLDR-LICENSE.txt).
            // Resources include CountryOutlines.json, simplified from Natural Earth
            // (public domain; credit "Made with Natural Earth"), see scripts/stamps.
            resources: [.process("Resources")]
        ),
        .testTarget(name: "PelagicKitTests", dependencies: ["PelagicKit"]),
    ]
)
