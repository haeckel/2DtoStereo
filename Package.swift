// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "TwoDToStereo",
    defaultLocalization: "ja",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(
            name: "2DtoStereo",
            targets: ["TwoDToStereo"]
        )
    ],
    dependencies: [
        .package(path: "../StereoStudioCore"),
        .package(path: "../stalign_src/Packages/StereoCore")
    ],
    targets: [
        .executableTarget(
            name: "TwoDToStereo",
            dependencies: [
                "StereoStudioCore",
                "StereoCore"
            ],
            path: "Sources/TwoDToStereo",
            exclude: [
                "Resources/NAFNetDeblur.mlmodelc",
                "Resources/StereoColorizer.mlmodelc"
            ],
            resources: [
                .process("Resources/Assets.xcassets"),
                .process("Resources/WelcomeIcon.png"),
                .process("Resources/help_ja.html"),
                .process("Resources/help_en.html"),
                .process("Resources/ja.lproj"),
                .process("Resources/en.lproj")
            ],
            cSettings: [
                .define("ACCELERATE_NEW_LAPACK", to: "1"),
                .define("ACCELERATE_LAPACK_ILP64", to: "1")
            ],
            swiftSettings: [
                .define("ACCELERATE_NEW_LAPACK"),
                .define("ACCELERATE_LAPACK_ILP64")
            ]
        ),
        .testTarget(
            name: "TwoDToStereoTests",
            dependencies: ["TwoDToStereo", "StereoStudioCore", "StereoCore"],
            path: "Tests/TwoDToStereoTests"
        )
    ]
)
