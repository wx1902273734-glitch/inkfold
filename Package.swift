// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "Inkfold",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "Inkfold", targets: ["Inkfold"])
    ],
    targets: [
        .executableTarget(
            name: "Inkfold",
            resources: [
                .process("Resources")
            ],
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("PDFKit"),
                .linkedFramework("WebKit")
            ]
        )
    ]
)
