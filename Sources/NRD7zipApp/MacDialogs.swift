import AppKit

/// Native AppKit dialogs, presented as sheets on the app window.
///
/// Everything here runs on the main actor. AppKit queues a sheet when the
/// window already shows one, so these never overlap or fight with each other,
/// which is what made the old SwiftUI alert-then-sheet hand-off crash.
@MainActor
enum MacDialogs {
    /// The app's top-level window. If a sheet is key, use the window it is
    /// attached to; AppKit then queues our sheet until that one has closed.
    private static var window: NSWindow? {
        var candidate = NSApp.keyWindow ?? NSApp.mainWindow
            ?? NSApp.windows.first { $0.isVisible && $0.canBecomeMain }
        while let parent = candidate?.sheetParent {
            candidate = parent
        }
        return candidate
    }

    /// Asks for an archive password in an NSAlert sheet with a secure field.
    /// Returns nil when the person cancels.
    static func askForPassword(archiveName: String, wrongPassword: Bool) async -> String? {
        let alert = NSAlert()
        alert.alertStyle = wrongPassword ? .warning : .informational
        alert.messageText = wrongPassword
            ? "Incorrect password"
            : "“\(archiveName)” is password-protected"
        alert.informativeText = wrongPassword
            ? "The password for “\(archiveName)” was not accepted. Try again."
            : "Enter the password to open and extract this archive. NRD7zip keeps it only while the archive is open."
        alert.addButton(withTitle: "OK")
        alert.addButton(withTitle: "Cancel")

        let field = NSSecureTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
        field.placeholderString = "Password"
        alert.accessoryView = field
        alert.window.initialFirstResponder = field

        let response = await present(alert)
        guard response == .alertFirstButtonReturn else { return nil }
        let password = field.stringValue
        return password.isEmpty ? nil : password
    }

    /// Shows an error without waiting for it to be dismissed.
    static func showError(_ message: String, title: String = "NRD7zip") {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = title
        alert.informativeText = message
        alert.addButton(withTitle: "OK")
        if let window {
            alert.beginSheetModal(for: window, completionHandler: nil)
        } else {
            alert.runModal()
        }
    }

    /// Asks for a destination folder. Returns nil when the person cancels.
    static func chooseFolder(title: String, prompt: String) async -> URL? {
        let panel = NSOpenPanel()
        panel.title = title
        panel.message = title
        panel.prompt = prompt
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        let response = await present(panel)
        return response == .OK ? panel.url : nil
    }

    /// Asks for archive files or folders to add. Returns an empty list on cancel.
    static func chooseItemsToArchive() async -> [URL] {
        let panel = NSOpenPanel()
        panel.title = "Choose files or folders to archive"
        panel.prompt = "Add"
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        let response = await present(panel)
        return response == .OK ? panel.urls : []
    }

    /// Asks for an archive to open. Returns nil when the person cancels.
    static func chooseArchive() async -> URL? {
        let panel = NSOpenPanel()
        panel.title = "Open an archive"
        panel.prompt = "Open"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        let response = await present(panel)
        return response == .OK ? panel.url : nil
    }

    /// Asks where to save a new archive. Returns nil when the person cancels.
    static func chooseArchiveDestination(defaultName: String) async -> URL? {
        let panel = NSSavePanel()
        panel.title = "Create an archive"
        panel.nameFieldStringValue = defaultName
        panel.canCreateDirectories = true
        panel.isExtensionHidden = false
        let response = await present(panel)
        return response == .OK ? panel.url : nil
    }

    /// The "…" button of the Add to Archive window. That window is itself a
    /// sheet, so the save panel is attached to it (a sheet on the main window
    /// would wait until the Add to Archive window closed).
    static func chooseArchiveLocation(current: URL) async -> URL? {
        let panel = NSSavePanel()
        panel.title = "Choose where to save the archive"
        panel.prompt = "Choose"
        panel.directoryURL = current.deletingLastPathComponent()
        panel.nameFieldStringValue = current.lastPathComponent
        panel.canCreateDirectories = true
        panel.isExtensionHidden = false
        guard let sheetWindow = NSApp.keyWindow, sheetWindow.sheetParent != nil else {
            return panel.runModal() == .OK ? panel.url : nil
        }
        let response = await withCheckedContinuation { continuation in
            panel.beginSheetModal(for: sheetWindow) { response in
                continuation.resume(returning: response)
            }
        }
        return response == .OK ? panel.url : nil
    }

    // MARK: - Presentation

    private static func present(_ alert: NSAlert) async -> NSApplication.ModalResponse {
        // Keystrokes only reach our fields while NRD7zip is the active app.
        AppActivation.bringToFront()
        guard let window else { return alert.runModal() }
        window.makeKeyAndOrderFront(nil)
        return await withCheckedContinuation { continuation in
            alert.beginSheetModal(for: window) { response in
                continuation.resume(returning: response)
            }
            focusAccessoryField(of: alert)
            // The sheet finishes attaching on the next run-loop turn; focus again
            // then, in case AppKit reset the first responder while laying it out.
            DispatchQueue.main.async {
                focusAccessoryField(of: alert)
            }
        }
    }

    private static func focusAccessoryField(of alert: NSAlert) {
        guard let field = alert.accessoryView else { return }
        alert.window.makeKey()
        alert.window.makeFirstResponder(field)
    }

    private static func present(_ panel: NSSavePanel) async -> NSApplication.ModalResponse {
        guard let window else { return panel.runModal() }
        return await withCheckedContinuation { continuation in
            panel.beginSheetModal(for: window) { response in
                continuation.resume(returning: response)
            }
        }
    }
}
