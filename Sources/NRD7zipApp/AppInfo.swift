import AppKit

/// Identifies the running build so a tester can tell which version is open.
enum AppInfo {
    /// Bump when making a build someone needs to recognise.
    static let fallbackVersion = "0.6.0"

    static var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? fallbackVersion
    }

    /// The git commit for a packaged app, or "dev" for swift run / Xcode.
    static var build: String {
        Bundle.main.object(forInfoDictionaryKey: "NRDBuildID") as? String ?? "dev"
    }

    static var isAppBundle: Bool {
        Bundle.main.bundleURL.pathExtension == "app"
    }

    static var summary: String {
        "NRD7zip \(version) (build \(build), \(isAppBundle ? "app bundle" : "not an app bundle"))"
    }

    /// Appends a line to ~/Library/Logs/NRD7zip.log (and the Terminal when run
    /// directly), so a launch that never shows a window can still be traced.
    static func log(_ message: String) {
        let line = "\(ISO8601DateFormatter().string(from: Date())) \(message)\n"
        FileHandle.standardError.write(Data(line.utf8))
        let logs = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Logs", isDirectory: true)
        try? FileManager.default.createDirectory(at: logs, withIntermediateDirectories: true)
        let file = logs.appendingPathComponent("NRD7zip.log")
        if let handle = try? FileHandle(forWritingTo: file) {
            handle.seekToEndOfFile()
            handle.write(Data(line.utf8))
            try? handle.close()
        } else {
            try? Data(line.utf8).write(to: file)
        }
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
