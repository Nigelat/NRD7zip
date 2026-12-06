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
    /// One model for the app, so the Finder "Add to Archive" service and the
    /// window work on the same state.
    static let shared = ArchiveModel()

    /// What the "Add to Archive" window is showing, or nil when it is closed.
    struct AddRequest: Identifiable {
        let id = UUID()
        var items: [URL]
        var options: ArchiveOptions
    }

    // Files chosen for a new archive.
    @Published var selectedFiles: [URL] = []

    // The open archive.
    @Published var archiveURL: URL?
    @Published var entries: [ArchiveEntry] = []
    @Published var selection = Set<ArchiveEntry.ID>()
    @Published var isEncrypted = false

    // Activity.
    @Published var busyMessage: String?
    /// Percentage of the running operation, when 7-Zip reports one.
    @Published var progress: Int?
    @Published var addRequest: AddRequest?
    @Published var log = AppInfo.summary + "\n\nChoose files to create an archive, or open an existing archive."

    /// Password for the open archive. Kept in memory only.
    var archivePassword: String?
    private var currentTask: Task<Void, Never>?
    /// Operations that arrived from Finder while another one was running.
    private var pendingJobs: [() -> Void] = []
    /// What the Extract window is showing, or nil when it is closed.
    @Published var extractRequest: ExtractRequest?
    /// The archive-level lines of the last listing (type, size, method…).
    @Published var archiveProperties: [(key: String, value: String)] = []

    var isBusy: Bool { busyMessage != nil }
    var hasArchive: Bool { archiveURL != nil }

    // MARK: - Commands

    func addFiles() {
        perform("Choosing files…") { model in
            let urls = await MacDialogs.chooseItemsToArchive()
            guard !urls.isEmpty else { return }
            if model.hasArchive { model.selectedFiles = [] }
            let newFiles = urls.filter { !model.selectedFiles.contains($0) }
            model.closeArchive()
            model.selectedFiles.append(contentsOf: newFiles)
            model.log = "Added \(newFiles.count) item(s). Choose the archive settings, then Create."
            // Open the "Add to Archive" window on the next main-loop turn, after
            // this operation has finished and cleared the busy state.
            DispatchQueue.main.async { model.showAddToArchive() }
        }
    }

    /// Files or folders sent from Finder (right-click > Services > Add to
    /// Archive with NRD7zip…). Replaces the current list and opens the window.
    func addFromFinder(_ urls: [URL]) {
        AppInfo.log("Finder service: \(urls.count) item(s)")
        guard !urls.isEmpty else { return }
        AppActivation.bringToFront()
        guard !isBusy else {
            MacDialogs.showError("NRD7zip is busy. Press Stop or wait for the current task to finish, then try again.")
            return
        }
        guard addRequest == nil else {
            MacDialogs.showError("An “Add to Archive” window is already open. Finish or cancel it first.")
            return
        }
        closeArchive()
        selectedFiles = urls
        log = "Added \(urls.count) item(s) from Finder. Choose the archive settings, then Create."
        showAddToArchive()
    }

    func noteAddCancelled() {
        log = "Archive not created. The \(selectedFiles.count) item(s) are still in the list; choose Create… to change the settings and try again."
    }

    /// Opens the "Add to Archive" window for the files in the list.
    func showAddToArchive() {
        guard !selectedFiles.isEmpty, !isBusy else { return }
        var options = ArchiveOptions.saved()
        let items = selectedFiles
        if options.format.isSingleFileOnly && items.count != 1 {
            options.format = .sevenZip
        }
        let folder = items[0].deletingLastPathComponent()
        options.archivePath = folder
            .appendingPathComponent(ArchiveOptions.defaultName(for: items))
            .appendingPathExtension(options.format.fileExtension)
            .path
        addRequest = AddRequest(items: items, options: options)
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

    /// Opens the Extract window for the selected entries, or everything when
    /// nothing is selected.
    func extract(onlySelection: Bool) {
        guard let url = archiveURL else { return }
        let paths = onlySelection ? selectedPaths() : []
        if onlySelection && paths.isEmpty { return }
        showExtractWindow(for: [url], paths: paths, fromOpenArchive: true)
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

    /// Creates the archive with the settings chosen in the "Add to Archive" window.
    func createArchive(with options: ArchiveOptions, items: [URL], remember: Bool = true, then after: AfterCreate = .open) {
        guard !items.isEmpty else { return }
        if remember { options.save() }
        let output = options.outputURL(defaultFolder: items[0].deletingLastPathComponent())
        let arguments = options.arguments(output: output, items: items)
        let password = options.usesPassword ? options.password : nil
        let fileManager = FileManager.default
        let existedBefore = fileManager.fileExists(atPath: output.path)
            || fileManager.fileExists(atPath: output.path + ".001")

        performQueued("Creating \(output.lastPathComponent)…") { model in
            var isFolder: ObjCBool = false
            let folder = output.deletingLastPathComponent()
            guard fileManager.fileExists(atPath: folder.path, isDirectory: &isFolder), isFolder.boolValue else {
                throw CreateError.missingFolder(folder.path)
            }

            AppInfo.log("Create: \(arguments.dropLast(items.count).joined(separator: " ")) [\(items.count) item(s)]")
            model.progress = 0
            let result: String
            do {
                // A bare -p makes 7-Zip ask for the password and then ask again to
                // verify it, so it is fed twice on standard input.
                result = try await SevenZipEngine.run(
                    arguments,
                    password: password.map { $0 + "\n" + $0 },
                    onProgress: { [weak model] percent in model?.progress = percent }
                )
            } catch {
                // Do not leave a half-written new archive behind.
                if !existedBefore { model.removePartialArchive(output) }
                throw error
            }

            model.selectedFiles = []
            if case .email = after {
                model.log = "Created \(output.lastPathComponent) for email.\n\n" + model.summary(of: result)
                MacDialogs.composeEmail(attaching: output)
                return
            }
            let opened = options.firstVolumeURL(for: output)
            model.archiveURL = opened
            model.archivePassword = password
            var message = "Created \(output.path)"
            if opened != output { message += "\nSplit into volumes; opened the first one, \(opened.lastPathComponent)." }
            if options.deleteAfterCompression { message += "\nThe original files were deleted." }
            model.log = message + "\n\n" + model.summary(of: result)
            try await model.loadContents(of: opened)
            model.log = message + "\n\n" + model.summary(of: result) + "\n\n" + model.log
            NSWorkspace.shared.activateFileViewerSelecting([opened])
        }
    }

    /// What happens once an archive has been created.
    enum AfterCreate {
        /// Open it in the window and select it in Finder.
        case open
        /// Attach it to a new email (Windows 7-Zip's "Compress and email").
        case email
    }

    enum CreateError: LocalizedError {
        case missingFolder(String)
        var errorDescription: String? {
            switch self {
            case let .missingFolder(path):
                return "The folder “\(path)” does not exist. Choose another place for the archive."
            }
        }
    }

    private func removePartialArchive(_ output: URL) {
        let fileManager = FileManager.default
        try? fileManager.removeItem(at: output)
        var index = 1
        while true {
            let volume = URL(fileURLWithPath: output.path + String(format: ".%03d", index))
            guard fileManager.fileExists(atPath: volume.path) else { break }
            try? fileManager.removeItem(at: volume)
            index += 1
        }
    }

    /// Stops the running operation. The busy state is cleared by the task itself.
    func cancel() {
        currentTask?.cancel()
    }

    // MARK: - Operation plumbing

    /// Runs one operation at a time. The busy state is set here and always
    /// cleared by `defer`, whatever the operation does.
    func perform(_ message: String, _ operation: @escaping @MainActor (ArchiveModel) async throws -> Void) {
        guard currentTask == nil else { return }
        busyMessage = message
        progress = nil
        currentTask = Task { [weak self] in
            guard let self else { return }
            defer {
                self.busyMessage = nil
                self.progress = nil
                self.currentTask = nil
                self.startNextPendingJob()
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

    /// Like `perform`, but when another operation is running the new one waits
    /// its turn instead of being dropped. Used for requests from Finder, which
    /// can arrive at any time (for example several right-clicks in a row).
    func performQueued(_ message: String, _ operation: @escaping @MainActor (ArchiveModel) async throws -> Void) {
        guard currentTask != nil else {
            perform(message, operation)
            return
        }
        pendingJobs.append { [weak self] in self?.performQueued(message, operation) }
        AppInfo.log("Queued: \(message) (\(pendingJobs.count) waiting)")
    }

    private func startNextPendingJob() {
        guard !pendingJobs.isEmpty else { return }
        let job = pendingJobs.removeFirst()
        // Next main-loop turn, after this task has fully finished.
        DispatchQueue.main.async { job() }
    }

    /// Lists the archive, asking for a password when 7-Zip needs one and asking
    /// again after a wrong one. Cancelling the prompt throws `cancelled`.
    func loadContents(of url: URL) async throws {
        busyMessage = "Reading \(url.lastPathComponent)…"
        let output = try await runWithPassword(["l", "-slt", url.path], archive: url, askFirst: false)
        let listed = ArchiveListing.parse(output)
        archiveProperties = ArchiveListing.properties(output)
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
    func runWithPassword(_ arguments: [String], archive: URL, askFirst: Bool) async throws -> String {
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

    func closeArchive() {
        archiveURL = nil
        entries = []
        selection = []
        isEncrypted = false
        archivePassword = nil
        archiveProperties = []
    }

    /// Paths of the selected entries, dropping items already covered by a
    /// selected parent folder (7-Zip extracts a folder's contents with it).
    func selectedPaths() -> [String] {
        let chosen = entries.filter { selection.contains($0.id) }
        let folders = chosen.filter(\.isFolder).map { $0.path + "/" }
        return chosen
            .filter { entry in !folders.contains { entry.path.hasPrefix($0) } }
            .map(\.path)
    }

    func summary(of output: String) -> String {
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
