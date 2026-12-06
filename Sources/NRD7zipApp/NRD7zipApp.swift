import AppKit
import Foundation
import SwiftUI

@main
struct NRD7zipApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    init() {
        // A write to a closed pipe must surface as an error, never kill the app.
        signal(SIGPIPE, SIG_IGN)
    }

    var body: some Scene {
        WindowGroup("NRD7zip \(AppInfo.version)") {
            ContentView()
        }
    }
}

/// Keyboard input only reaches NRD7zip while it is the active app. Started as a
/// bare executable (swift run, Xcode) macOS may leave Terminal active, so the
/// supported way to run it is the app bundle from scripts/make-app.sh. For bare
/// runs we still promote the process to a regular app and ask to be activated.
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationWillFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        AppActivation.bringToFront()
        NSLog("%@", AppInfo.activationReport)
        // Report again once launch settles, to show whether activation stuck.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
            NSLog("%@", AppInfo.activationReport)
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }
}

@MainActor
enum AppActivation {
    static func bringToFront() {
        if #available(macOS 14.0, *) {
            NSApp.activate()
        } else {
            NSApp.activate(ignoringOtherApps: true)
        }
        NSApp.windows.first { $0.canBecomeMain }?.makeKeyAndOrderFront(nil)
    }
}
