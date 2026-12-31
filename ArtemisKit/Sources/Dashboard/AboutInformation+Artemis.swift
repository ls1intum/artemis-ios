//
//  AboutInformation+Artemis.swift
//  ArtemisKit
//

import Account
import Foundation

extension AboutInformation {
    /// Where bug reports of the app go, and the third-party libraries the app contains.
    /// A library enters the list when the app or one of the core modules links it, see `Package.resolved`.
    static let artemis = AboutInformation(
        // The literals are fixed and valid.
        // swiftlint:disable force_unwrapping
        bugReportURL: URL(string: "https://github.com/ls1intum/artemis-ios/issues/new")!,
        libraries: [
            OpenSourceLibrary(name: "Apollon and its dependencies", license: "MIT and others",
                              licenseURL: URL(string: "https://github.com/ls1intum/Apollon/releases/download/go-renderer-mobile-v0.1.0/THIRD-PARTY-NOTICES.txt")!),
            OpenSourceLibrary(name: "CryptoSwift", license: "CryptoSwift License",
                              licenseURL: URL(string: "https://github.com/krzyzanowskim/CryptoSwift/blob/main/LICENSE")!),
            OpenSourceLibrary(name: "GzipSwift", license: "MIT",
                              licenseURL: URL(string: "https://github.com/1024jp/GzipSwift/blob/main/LICENSE")!),
            OpenSourceLibrary(name: "Kingfisher", license: "MIT",
                              licenseURL: URL(string: "https://github.com/onevcat/Kingfisher/blob/master/LICENSE")!),
            OpenSourceLibrary(name: "NetworkImage", license: "MIT",
                              licenseURL: URL(string: "https://github.com/gonzalezreal/NetworkImage/blob/main/LICENSE")!),
            OpenSourceLibrary(name: "Reachability.swift", license: "MIT",
                              licenseURL: URL(string: "https://github.com/ashleymills/Reachability.swift/blob/master/LICENSE")!),
            OpenSourceLibrary(name: "Smile", license: "MIT",
                              licenseURL: URL(string: "https://github.com/onmyway133/Smile/blob/master/LICENSE.md")!),
            OpenSourceLibrary(name: "Swift Collections", license: "Apache 2.0",
                              licenseURL: URL(string: "https://github.com/apple/swift-collections/blob/main/LICENSE.txt")!),
            OpenSourceLibrary(name: "Swift HTTP Types", license: "Apache 2.0",
                              licenseURL: URL(string: "https://github.com/apple/swift-http-types/blob/main/LICENSE.txt")!),
            OpenSourceLibrary(name: "Swift Markdown UI", license: "MIT",
                              licenseURL: URL(string: "https://github.com/gonzalezreal/swift-markdown-ui/blob/main/LICENSE")!),
            OpenSourceLibrary(name: "Swift OpenAPI Runtime", license: "Apache 2.0",
                              licenseURL: URL(string: "https://github.com/apple/swift-openapi-runtime/blob/main/LICENSE.txt")!),
            OpenSourceLibrary(name: "Swift OpenAPI URLSession", license: "Apache 2.0",
                              licenseURL: URL(string: "https://github.com/apple/swift-openapi-urlsession/blob/main/LICENSE.txt")!),
            OpenSourceLibrary(name: "swift-cmark", license: "BSD 2-Clause",
                              licenseURL: URL(string: "https://github.com/swiftlang/swift-cmark/blob/gfm/COPYING")!),
            OpenSourceLibrary(name: "SwiftStomp", license: "MIT",
                              licenseURL: URL(string: "https://github.com/Romixery/SwiftStomp/blob/master/LICENSE")!),
            OpenSourceLibrary(name: "SwiftyBeaver", license: "MIT",
                              licenseURL: URL(string: "https://github.com/SwiftyBeaver/SwiftyBeaver/blob/master/LICENSE")!)
        ]
        // swiftlint:enable force_unwrapping
    )
}
