import AppKit

/// Identifies the running build so a tester can tell which version is open.
enum AppInfo {
    /// Bump when making a build someone needs to recognise.
    static let fallbackVersion = "0.2.0"

    static var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? fallbackVersion
    }

    /// The git commit for a packaged app, or "dev" for swift run / Xcode.
    static var build: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "dev"
    }

    static var isAppBundle: Bool {
        Bundle.main.bundleURL.pathExtension == "app"
    }

    static var summary: String {
        "NRD7zip \(version) (build \(build), \(isAppBundle ? "app bundle" : "not an app bundle"))"
    }

    @MainActor
    static var activationReport: String {
        let policy: String
        switch NSApp.activationPolicy() {
        case .regular: policy = "regular"
        case .accessory: policy = "accessory"
        case .prohibited: policy = "prohibited"
        @unknown default: policy = "unknown"
        }
        return "\(summary); activation policy: \(policy); active: \(NSApp.isActive ? "yes" : "no")"
    }
}
