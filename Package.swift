// swift-tools-version:5.9
import PackageDescription

// FlickCore is the cross-platform core: Foundation only, no Apple frameworks, built and
// tested on Linux in CI to keep it that way . Everything else
// is the macOS app and its Mac-only helpers, so it's only declared when building on macOS.

var products: [Product] = []
var targets: [Target] = [
    // Ranking, habits, Go to matching, web-app rules, suggestions, config.
    .target(name: "FlickCore"),
    .testTarget(name: "FlickCoreTests", dependencies: ["FlickCore"]),
]

#if os(macOS)
products += [
    .executable(name: "Flick", targets: ["Flick"]),
]
targets += [
    // macOS-only helpers without UI: Screen Time history readers, Chrome AppleScript.
    .target(name: "FlickMac", dependencies: ["FlickCore"]),
    // The macOS app: hotkeys, panels, windows and Spaces, Accessibility drivers, settings.
    .executableTarget(name: "Flick", dependencies: ["FlickCore", "FlickMac"]),
    .testTarget(name: "FlickMacTests", dependencies: ["FlickCore", "FlickMac"]),
]
#endif

let package = Package(
    name: "Flick",
    platforms: [.macOS(.v14)],
    products: products,
    targets: targets
)
