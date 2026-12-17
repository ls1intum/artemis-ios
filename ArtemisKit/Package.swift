// swift-tools-version: 6.4.3
// The swift-tools-version declares the minimum version of Swift required to build this package.

import PackageDescription

let package = Package(
    name: "ArtemisKit",
    defaultLocalization: "en",
    platforms: [
        .iOS(.v26)
    ],
    products: [
        // Products define the executables and libraries a package produces, making them visible to other packages.
        .library(
            name: "ArtemisKit",
            targets: [
                "ArtemisKit"
            ])
    ],
    dependencies: [
        .package(url: "https://github.com/onmyway133/Smile", revision: "6bacbf7"),
//        .package(url: "https://github.com/ls1intum/apollon-ios-module", .upToNextMajor(from: "1.0.9")), // Disabled because not working
//        .package(url: "https://github.com/ls1intum/artemis-ios-core-modules", .upToNextMajor(from: "21.1.0")),
        .package(url: "https://github.com/ls1intum/artemis-ios-core-modules", .upToNextMajor(from: "26.1.0")),
        .package(url: "https://github.com/mac-cain13/R.swift.git", from: "7.8.0")
    ],
    targets: [
        // Targets are the basic building blocks of a package, defining a module or a test suite.
        // Targets can depend on other targets in this package and products from dependencies.
        .target(
            name: "ArtemisKit",
            dependencies: [
                "CourseRegistration",
                "CourseView",
                "Dashboard",
                "Iris",
                "Messages",
                "Navigation",
                "Notifications",
                .product(name: "Login", package: "artemis-ios-core-modules"),
                .product(name: "ProfileInfo", package: "artemis-ios-core-modules"),
                .product(name: "RswiftLibrary", package: "R.swift")
            ],
            plugins: [
                .plugin(name: "RswiftGeneratePublicResources", package: "R.swift")
            ]),
        .target(
            name: "Calendar",
            dependencies: [
                "Extensions",
                .product(name: "APIClient", package: "artemis-ios-core-modules"),
                .product(name: "DesignLibrary", package: "artemis-ios-core-modules"),
                .product(name: "SharedModels", package: "artemis-ios-core-modules"),
                .product(name: "SharedServices", package: "artemis-ios-core-modules"),
                .product(name: "RswiftLibrary", package: "R.swift")
            ],
            plugins: [
                .plugin(name: "RswiftGeneratePublicResources", package: "R.swift")
            ]),
        .target(
            name: "CourseRegistration",
            dependencies: [
                .product(name: "APIClient", package: "artemis-ios-core-modules"),
                .product(name: "DesignLibrary", package: "artemis-ios-core-modules"),
                .product(name: "SharedModels", package: "artemis-ios-core-modules"),
                .product(name: "RswiftLibrary", package: "R.swift")
            ],
            plugins: [
                .plugin(name: "RswiftGeneratePublicResources", package: "R.swift")
            ]),
        .target(
            name: "CourseView",
            dependencies: [
                "Calendar",
                "Extensions",
                "Faq",
                "Iris",
                "Messages",
                "Navigation",
                "Notifications",
                "Quiz",
                "Search",
                // Apollon disabled because not working
//                .product(name: "ApollonEdit", package: "apollon-ios-module"),
//                .product(name: "ApollonView", package: "apollon-ios-module"),
//                .product(name: "ApollonShared", package: "apollon-ios-module"),
                .product(name: "APIClient", package: "artemis-ios-core-modules"),
                .product(name: "ArtemisMarkdown", package: "artemis-ios-core-modules"),
                .product(name: "Common", package: "artemis-ios-core-modules"),
                .product(name: "ProfileInfo", package: "artemis-ios-core-modules"),
                .product(name: "SharedModels", package: "artemis-ios-core-modules"),
                .product(name: "SharedServices", package: "artemis-ios-core-modules"),
                .product(name: "UserStore", package: "artemis-ios-core-modules"),
                .product(name: "RswiftLibrary", package: "R.swift")
            ],
            resources: [.copy("Resources/ModelReview")],
            plugins: [
                .plugin(name: "RswiftGeneratePublicResources", package: "R.swift")
            ]),
        .target(
            name: "Dashboard",
            dependencies: [
                "CourseRegistration",
                "CourseView",
                "Navigation",
                "Notifications",
                .product(name: "Account", package: "artemis-ios-core-modules"),
                .product(name: "APIClient", package: "artemis-ios-core-modules"),
                .product(name: "DesignLibrary", package: "artemis-ios-core-modules"),
                .product(name: "ProfileInfo", package: "artemis-ios-core-modules"),
                .product(name: "SharedModels", package: "artemis-ios-core-modules"),
                .product(name: "SharedServices", package: "artemis-ios-core-modules"),
                .product(name: "RswiftLibrary", package: "R.swift")
            ],
            plugins: [
                .plugin(name: "RswiftGeneratePublicResources", package: "R.swift")
            ]),
        .target(
            name: "Extensions",
            dependencies: [
                .product(name: "Common", package: "artemis-ios-core-modules"),
                .product(name: "UserStore", package: "artemis-ios-core-modules")
            ]),
        .target(
            name: "Iris",
            dependencies: [
                .product(name: "Account", package: "artemis-ios-core-modules"),
                .product(name: "APIClient", package: "artemis-ios-core-modules"),
                .product(name: "Common", package: "artemis-ios-core-modules"),
                .product(name: "DesignLibrary", package: "artemis-ios-core-modules"),
                .product(name: "SharedModels", package: "artemis-ios-core-modules"),
                .product(name: "ProfileInfo", package: "artemis-ios-core-modules"),
                "Navigation",
                "Notifications",
                .product(name: "RswiftLibrary", package: "R.swift")
            ],
            plugins: [
                .plugin(name: "RswiftGeneratePublicResources", package: "R.swift")
            ]),
        .target(
            name: "Faq",
            dependencies: [
                "Extensions",
                "Navigation",
                "Notifications",
                .product(name: "APIClient", package: "artemis-ios-core-modules"),
                .product(name: "ArtemisMarkdown", package: "artemis-ios-core-modules"),
                .product(name: "DesignLibrary", package: "artemis-ios-core-modules"),
                .product(name: "SharedModels", package: "artemis-ios-core-modules"),
                .product(name: "SharedServices", package: "artemis-ios-core-modules"),
                .product(name: "UserStore", package: "artemis-ios-core-modules"),
                .product(name: "RswiftLibrary", package: "R.swift")
            ],
            plugins: [
                .plugin(name: "RswiftGeneratePublicResources", package: "R.swift")
            ]),
        .target(
            name: "Messages",
            dependencies: [
                "Extensions",
                "Faq",
                "Navigation",
                "Notifications",
                .product(name: "Smile", package: "Smile"),
                .product(name: "APIClient", package: "artemis-ios-core-modules"),
                .product(name: "ArtemisMarkdown", package: "artemis-ios-core-modules"),
                .product(name: "DesignLibrary", package: "artemis-ios-core-modules"),
                .product(name: "SharedModels", package: "artemis-ios-core-modules"),
                .product(name: "SharedServices", package: "artemis-ios-core-modules"),
                .product(name: "UserStore", package: "artemis-ios-core-modules"),
                .product(name: "RswiftLibrary", package: "R.swift")
            ],
            plugins: [
                .plugin(name: "RswiftGeneratePublicResources", package: "R.swift")
            ]),
        .target(
            name: "Navigation",
            dependencies: [
                "Extensions",
                .product(name: "Common", package: "artemis-ios-core-modules"),
                .product(name: "SharedModels", package: "artemis-ios-core-modules"),
                .product(name: "SharedServices", package: "artemis-ios-core-modules"),
                .product(name: "UserStore", package: "artemis-ios-core-modules"),
                .product(name: "RswiftLibrary", package: "R.swift")
            ],
            plugins: [
                .plugin(name: "RswiftGeneratePublicResources", package: "R.swift")
            ]),
        .target(
            name: "Notifications",
            dependencies: [
                "Extensions",
                "Navigation",
                .product(name: "APIClient", package: "artemis-ios-core-modules"),
                .product(name: "DesignLibrary", package: "artemis-ios-core-modules"),
                .product(name: "SharedModels", package: "artemis-ios-core-modules"),
                .product(name: "PushNotifications", package: "artemis-ios-core-modules"),
                .product(name: "UserStore", package: "artemis-ios-core-modules"),
                .product(name: "RswiftLibrary", package: "R.swift")
            ],
            plugins: [
                .plugin(name: "RswiftGeneratePublicResources", package: "R.swift")
            ]),
        .target(
            name: "Quiz",
            dependencies: [
                "Extensions",
                .product(name: "APIClient", package: "artemis-ios-core-modules"),
                .product(name: "ArtemisMarkdown", package: "artemis-ios-core-modules"),
                .product(name: "DesignLibrary", package: "artemis-ios-core-modules"),
                .product(name: "SharedModels", package: "artemis-ios-core-modules"),
                .product(name: "UserStore", package: "artemis-ios-core-modules"),
                .product(name: "RswiftLibrary", package: "R.swift")
            ],
            plugins: [
                .plugin(name: "RswiftGeneratePublicResources", package: "R.swift")
            ]),
        .target(
            name: "Search",
            dependencies: [
                "Extensions",
                "Navigation",
                "Notifications",
                .product(name: "APIClient", package: "artemis-ios-core-modules"),
                .product(name: "Common", package: "artemis-ios-core-modules"),
                .product(name: "ProfileInfo", package: "artemis-ios-core-modules"),
                .product(name: "SharedModels", package: "artemis-ios-core-modules"),
                .product(name: "SharedServices", package: "artemis-ios-core-modules"),
                .product(name: "UserStore", package: "artemis-ios-core-modules"),
                .product(name: "RswiftLibrary", package: "R.swift")
            ],
            plugins: [
                .plugin(name: "RswiftGeneratePublicResources", package: "R.swift")
            ]),
        .testTarget(
            name: "ArtemisKitTests",
            dependencies: [
                "ArtemisKit",
                "CourseView",
                "Iris",
                "Messages",
                "Navigation",
                "Notifications",
                "Quiz",
                .product(name: "PushNotifications", package: "artemis-ios-core-modules")
            ],
            resources: [.copy("Results/Fixtures")])
    ],
    swiftLanguageModes: [.v6]
)

// The features that Swift 7 turns on by default. Every target opts in, so new code gets the safer behavior.
let upcomingFeatures: [SwiftSetting] = [
    .enableUpcomingFeature("MemberImportVisibility"),
    .enableUpcomingFeature("InferIsolatedConformances"),
    .enableUpcomingFeature("NonisolatedNonsendingByDefault"),
    .enableUpcomingFeature("ImmutableWeakCaptures")
]

for target in package.targets {
    target.swiftSettings = (target.swiftSettings ?? []) + upcomingFeatures
}
