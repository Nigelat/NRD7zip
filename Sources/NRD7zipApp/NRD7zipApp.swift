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
        WindowGroup {
            ContentView()
        }
    }
}

/// Started with `swift run` or from Xcode, the app is a bare executable with
/// no .app bundle or Info.plist. macOS then does not treat it as a regular
/// foreground app: it gets no Dock icon or menu bar, and keystrokes keep going
/// to the previously active app (such as Terminal) instead of our text fields.
/// Promoting it to a regular app and activating it fixes keyboard input.
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationWillFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.activate(ignoringOtherApps: true)
        NSApp.windows.first { $0.canBecomeMain }?.makeKeyAndOrderFront(nil)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }
}
