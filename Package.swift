// swift-tools-version:6.0
// Nur: a notch companion for macOS. See ARCHITECTURE.md for which agent owns which target.
import PackageDescription

let package = Package(
    name: "Nur",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "NurApp", targets: ["NurApp"]),
        .executable(name: "NurCatPreview", targets: ["NurCatPreview"]),
    ],
    dependencies: [
        .package(url: "https://github.com/batoulapps/adhan-swift", from: "1.4.0"),
    ],
    targets: [
        // Shared contracts. Owned by the orchestrator; change only via ARCHITECTURE.md process.
        .target(name: "NurCore", path: "Sources/NurCore"),
        // The animated cat (SwiftUI). Owner: cat-design agent.
        .target(name: "NurCat", dependencies: ["NurCore"], path: "Sources/NurCat"),
        // Standalone window that shows every mood and idle behaviour. Owner: cat-design agent.
        .executableTarget(name: "NurCatPreview", dependencies: ["NurCore", "NurCat"], path: "Sources/NurCatPreview"),
        // Prayer times, salah lock overlay, exceptions, streaks. Owner: salah agent.
        .target(name: "NurSalah", dependencies: ["NurCore", .product(name: "Adhan", package: "adhan-swift")], path: "Sources/NurSalah"),
        // Content shield (local bridge for the browser extension) + halal restaurant checker. Owner: shield agent.
        .target(name: "NurShield", dependencies: ["NurCore"], path: "Sources/NurShield"),
        // App shell: notch island, chat, LLM agent, settings, wiring. Owner: app-shell agent.
        .executableTarget(name: "NurApp", dependencies: ["NurCore", "NurCat", "NurSalah", "NurShield"], path: "Sources/NurApp"),
        .testTarget(name: "NurTests", dependencies: ["NurCore", "NurSalah", "NurShield", "NurApp"], path: "Tests/NurTests"),
    ],
    swiftLanguageModes: [.v5]
)
