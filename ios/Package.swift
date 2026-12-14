// swift-tools-version: 6.0
// Pocket Ledger — native iOS app, built with xtool (https://xtool.sh) on Linux/WSL or macOS.
import PackageDescription
import Foundation

// LedgerCore is plain Foundation so it builds and tests on Linux too.
// Set LEDGER_CORE_ONLY=1 to build/test just the core on a machine without the iOS SDK.
let coreOnly = ProcessInfo.processInfo.environment["LEDGER_CORE_ONLY"] != nil
let swift5: [SwiftSetting] = [.swiftLanguageMode(.v5)]

var products: [Product] = [.library(name: "LedgerCore", targets: ["LedgerCore"])]
var targets: [Target] = [
    .target(name: "LedgerCore", swiftSettings: swift5),
    .testTarget(name: "LedgerCoreTests", dependencies: ["LedgerCore"], swiftSettings: swift5),
]
if !coreOnly {
    products.insert(.library(name: "PocketLedger", targets: ["PocketLedger"]), at: 0)
    targets.append(.target(name: "PocketLedger", dependencies: ["LedgerCore"], swiftSettings: swift5))
}

let package = Package(
    name: "PocketLedger",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: products,
    targets: targets
)
