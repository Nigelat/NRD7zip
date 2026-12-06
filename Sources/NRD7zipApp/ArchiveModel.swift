import AppKit
import Foundation

/// All archive state and the operations that change it.
///
/// The whole type is main-actor isolated, so every `@Published` change and
/// every dialog happens on the main thread. Each operation runs in one task
/// whose `defer` always clears the busy state, whatever happens: success,
/// error, wrong password, cancelled prompt or a press of Stop.
@MainActor
final class ArchiveModel: ObservableObject {
    static let formats = ["7z", "zip", "tar"]

    // Files chosen for a new archive.
    @Published var selectedFiles: [URL] = []

    // The open archive.
    @Published private(set) var archiveURL: URL?
    @Published private(set) var entries: [ArchiveEntry] = []
    @Published var selection = Set<ArchiveEntry.ID>()
    @Published private(set) var isEncrypted = false

    // Activity.
    @Published private(set) var busyMessage: String?
    @Published private(set) var log = AppInfo.summary + "\n\nChoose files to create an archive, or open an existing archive."

    // Create options.
    @Published var archiveFormat = "7z"
    @Published var createPassword = ""
    @Published var confirmPassword = ""
    @Published var encryptFileNames = false

    /// Password for the open archive. Kept in memory only.
    private var archivePassword: String?
    private var currentTask: Task<Void, Never>?

    var isBusy: Bool { busyMessage != nil }
    var hasArchive: Bool { archiveURL != nil }

    // MARK: - Commands

    func addFiles() {
        perform("Choosing files…") { model in
            let urls = await MacDialogs.chooseItemsToArchive()
            guard !urls.isEmpty else { return }
            let newFiles = urls.filter { !model.selectedFiles.contains($0) }
            model.closeArchive()
            model.selectedFiles.append(contentsOf: newFiles)
            model.log = "Added \(newFiles.count) item(s). Choose Create to continue."
        }
    }

    func removeAllFiles() {
        guard !isBusy else { return }
        selectedFiles.removeAll()
    }

    func openArchive() {
        perform("Opening archive…") { model in
            guard let url = await MacDialogs.chooseArchive() else { return }
            model.closeArchive()
            model.selectedFiles = []
            model.archiveURL = url
            try await model.loadContents(of: url)
        }
    }

    func reload() {
        guard let url = archiveURL else { return }
        perform("Reading \(url.lastPathComponent)…") { model in
            try await model.loadContents(of: url)
        }
    }

    func enterPassword() {
        guard let url = archiveURL else { return }
        perform("Waiting for password…") { model in
            guard let password = await MacDialogs.askForPassword(
                archiveName: url.lastPathComponent, wrongPassword: false
            ) else { return }
            model.archivePassword = password
            try await model.loadContents(of: url)
        }
    }

    /// Extracts the selected entries, or everything when nothing is selected.
    func extract(onlySelection: Bool) {
        guard let url = archiveURL else { return }
        let paths = onlySelection ? selectedPaths() : []
        if onlySelection && paths.isEmpty { return }

        perform("Choosing destination…") { model in
            guard let destination = await MacDialogs.chooseFolder(
                title: paths.isEmpty
                    ? "Choose where to extract “\(url.lastPathComponent)”"
                    : "Choose where to extract \(paths.count) selected item(s)",
                prompt: "Extract"
            ) else { return }

            var arguments = ["x", "-y", "-bsp0", "-spd", "-o\(destination.path)", url.path]
            if !paths.isEmpty {
                // "--" stops switch parsing so a name starting with "-" is a name,
                // and -spd above turns off wildcard matching for names like "a*.txt".
                arguments.append("--")
                arguments.append(contentsOf: paths)
            }
            model.busyMessage = "Extracting to \(destination.path)…"
            let output = try await model.runWithPassword(arguments, archive: url, askFirst: model.isEncrypted)
            model.log = "Extracted \(paths.isEmpty ? "all items" : "\(paths.count) item(s)") to \(destination.path)\n\n"
                + model.summary(of: output)
            NSWorkspace.shared.activateFileViewerSelecting([destination])
        }
    }

    func testArchive() {
        guard let url = archiveURL else { return }
        perform("Testing \(url.lastPathComponent)…") { model in
            let output = try await model.runWithPassword(
                ["t", "-bsp0", url.path], archive: url, askFirst: model.isEncrypted
            )
            model.log = "Archive test passed.\n\n" + model.summary(of: output)
        }
    }

    func createArchive() {
        let format = archiveFormat
        let password = createPassword
        let encryptNames = encryptFileNames && format == "7z"
        let files = selectedFiles
        guard !files.isEmpty else { return }

        perform("Choosing destination…") { model in
            guard let destination = await MacDialogs.chooseArchiveDestination(defaultName: "Archive.\(format)") else {
                return
            }
            let outputURL = destination.pathExtension.lowercased() == format
                ? destination
                : destination.appendingPathExtension(format)

            var arguments = ["a", "-t\(format)", "-bsp0", "-spd"]
            if !password.isEmpty {
                // A bare -p makes 7-Zip ask for the password (and, when creating,
                // ask again to verify it), so it is fed twice on standard input.
                arguments.append("-p")
                if encryptNames { arguments.append("-mhe=on") }
            }
            arguments.append(outputURL.path)
            arguments.append("--")
            arguments.append(contentsOf: files.map(\.path))

            model.busyMessage = "Creating \(outputURL.lastPathComponent)…"
            let output = try await SevenZipEngine.run(
                arguments,
                password: password.isEmpty ? nil : password + "\n" + password
            )
            model.clearCreateOptions()
            model.selectedFiles = []
            model.archiveURL = outputURL
            model.archivePassword = password.isEmpty ? nil : password
            model.log = "Created \(outputURL.path)\n\n" + model.summary(of: output)
            try await model.loadContents(of: outputURL)
        }
    }

    /// Stops the running operation. The busy state is cleared by the task itself.
    func cancel() {
        currentTask?.cancel()
    }

    // MARK: - Operation plumbing

    /// Runs one operation at a time. The busy state is set here and always
    /// cleared by `defer`, whatever the operation does.
    private func perform(_ message: String, _ operation: @escaping @MainActor (ArchiveModel) async throws -> Void) {
        guard currentTask == nil else { return }
        busyMessage = message
        currentTask = Task { [weak self] in
            guard let self else { return }
            defer {
                self.busyMessage = nil
                self.currentTask = nil
            }
            do {
                try await operation(self)
            } catch SevenZipEngine.EngineError.cancelled {
                self.log = "Cancelled."
            } catch is CancellationError {
                self.log = "Cancelled."
            } catch {
                self.log = "Operation failed.\n\n" + error.localizedDescription
                MacDialogs.showError(error.localizedDescription)
            }
        }
    }

    /// Lists the archive, asking for a password when 7-Zip needs one and asking
    /// again after a wrong one. Cancelling the prompt throws `cancelled`.
    private func loadContents(of url: URL) async throws {
        busyMessage = "Reading \(url.lastPathComponent)…"
        let output = try await runWithPassword(["l", "-slt", url.path], archive: url, askFirst: false)
        let listed = ArchiveListing.parse(output)
        entries = listed
        selection = []
        isEncrypted = archivePassword != nil || listed.contains(where: \.isEncrypted)
        log = listed.isEmpty
            ? "The archive contains no entries."
            : "Loaded \(listed.count) item(s) from \(url.lastPathComponent)."
                + (isEncrypted ? "\nThis archive is password-protected." : "")
    }

    /// Runs a command that may need the archive password.
    ///
    /// * `askFirst`: prompt before running when the archive is known to be
    ///   encrypted and no password has been entered yet.
    /// * On "password required" or "wrong password", prompt and retry.
    /// * Cancelling the prompt throws `cancelled`.
    private func runWithPassword(_ arguments: [String], archive: URL, askFirst: Bool) async throws -> String {
        let name = archive.lastPathComponent
        let workingMessage = busyMessage

        if askFirst && archivePassword == nil {
            try await promptForPassword(archiveName: name, wrongPassword: false)
            busyMessage = workingMessage
        }

        while true {
            try Task.checkCancellation()
            do {
                return try await SevenZipEngine.run(arguments, password: archivePassword)
            } catch SevenZipEngine.EngineError.passwordRequired {
                try await promptForPassword(archiveName: name, wrongPassword: false)
            } catch SevenZipEngine.EngineError.wrongPassword {
                archivePassword = nil
                try await promptForPassword(archiveName: name, wrongPassword: true)
            }
            busyMessage = workingMessage
        }
    }

    private func promptForPassword(archiveName: String, wrongPassword: Bool) async throws {
        busyMessage = "Waiting for password…"
        guard let password = await MacDialogs.askForPassword(
            archiveName: archiveName, wrongPassword: wrongPassword
        ) else {
            throw SevenZipEngine.EngineError.cancelled
        }
        archivePassword = password
    }

    private func closeArchive() {
        archiveURL = nil
        entries = []
        selection = []
        isEncrypted = false
        archivePassword = nil
    }

    private func clearCreateOptions() {
        createPassword = ""
        confirmPassword = ""
        encryptFileNames = false
    }

    /// Paths of the selected entries, dropping items already covered by a
    /// selected parent folder (7-Zip extracts a folder's contents with it).
    private func selectedPaths() -> [String] {
        let chosen = entries.filter { selection.contains($0.id) }
        let folders = chosen.filter(\.isFolder).map { $0.path + "/" }
        return chosen
            .filter { entry in !folders.contains { entry.path.hasPrefix($0) } }
            .map(\.path)
    }

    private func summary(of output: String) -> String {
        output
            .split(whereSeparator: \.isNewline)
            .map(String.init)
            .filter { line in
                ["Everything is Ok", "Folders:", "Files:", "Size:", "Compressed:", "Archive size:", "WARNING", "ERROR"]
                    .contains { line.hasPrefix($0) }
            }
            .joined(separator: "\n")
    }
}
