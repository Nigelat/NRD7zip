import AppKit
import Foundation
import SwiftUI

@main
struct NRD7zipApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    init() {
        // A write to a closed pipe must surface as an error, never kill the app.
        signal(SIGPIPE, SIG_IGN)
        AppInfo.log("Starting \(AppInfo.summary) on macOS \(ProcessInfo.processInfo.operatingSystemVersionString), executable \(Bundle.main.executablePath ?? "?")")
    }

    var body: some Scene {
        WindowGroup("NRD7zip \(AppInfo.version)") {
            ContentView()
        }
        .commands {
            CommandGroup(replacing: .appInfo) {
                Button("About NRD7zip") {
                    AboutWindowController.shared.show()
                }
            }
        }
    }
}

/// Keyboard input only reaches NRD7zip while it is the active app. Started as a
/// bare executable (swift run, Xcode) macOS may leave Terminal active, so the
/// supported way to run it is the app bundle from scripts/make-app.sh. For bare
/// runs we still promote the process to a regular app and ask to be activated.
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let finderService = FinderServiceProvider()

    func applicationWillFinishLaunching(_ notification: Notification) {
        AppInfo.log("Will finish launching")
        // Set before launch finishes so a Finder request that launched the app
        // is delivered to us.
        NSApp.servicesProvider = finderService
        NSUpdateDynamicServices()
        // A real .app bundle is already a regular app; only bare executables
        // (swift run, Xcode) need promoting.
        if !AppInfo.isAppBundle {
            NSApp.setActivationPolicy(.regular)
        }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        AppInfo.log("Did finish launching; windows: \(NSApp.windows.count)")
        AppActivation.bringToFront()
        AppInfo.log(AppInfo.activationReport)
        // Report again once launch settles, to show whether activation stuck.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
            AppInfo.log(AppInfo.activationReport + "; windows: \(NSApp.windows.count)")
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }
}

@MainActor
enum AppActivation {
    static func activate() {
        if #available(macOS 14.0, *) {
            NSApp.activate()
        } else {
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    static func bringToFront() {
        activate()
        NSApp.windows.first { $0.canBecomeMain }?.makeKeyAndOrderFront(nil)
    }
}

/// Handles Finder's right-click > Services > "Add to Archive with NRD7zip…".
/// The menu item is declared under NSServices in the app's Info.plist
/// (see scripts/make-app.sh); macOS calls this method with the selected files
/// and folders on a pasteboard.
final class FinderServiceProvider: NSObject {
    @objc(addToArchive:userData:error:)
    func addToArchive(_ pasteboard: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString?>) {
        var urls = (pasteboard.readObjects(
            forClasses: [NSURL.self],
            options: [.urlReadingFileURLsOnly: true]
        ) as? [URL]) ?? []
        if urls.isEmpty,
           let paths = pasteboard.propertyList(forType: NSPasteboard.PasteboardType("NSFilenamesPboardType")) as? [String] {
            urls = paths.map { URL(fileURLWithPath: $0) }
        }
        let items = urls.map(\.standardizedFileURL)
        Task { @MainActor in
            ArchiveModel.shared.addFromFinder(items)
        }
    }
}
