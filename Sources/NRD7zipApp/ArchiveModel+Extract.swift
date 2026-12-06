import AppKit
import Foundation

/// What the Extract window is showing.
struct ExtractRequest: Identifiable {
    let id = UUID()
    var archives: [URL]
    /// Archive paths to extract; empty means everything.
    var paths: [String]
    /// True when started from the archive open in the main window.
    var fromOpenArchive: Bool
    var destination: String
    var eachInOwnFolder: Bool
    var options: ExtractOptions
    var password: String = ""
}

/// Where a batch of archives is extracted.
enum ExtractTarget {
    /// Into the folder that holds each archive (Windows: "Extract Here").
    case here
    /// Into a folder named after each archive, next to it
    /// (Windows: Extract to "Name\").
    case ownFolders
    /// Into a chosen folder, optionally one sub-folder per archive.
    case folder(URL, eachInOwnFolder: Bool)
}

/// The archive password for a batch. A password that worked for one archive is
/// tried first on the next, as Windows 7-Zip does.
@MainActor
final class PasswordState {
    var password: String?
    /// True once the person typed a password for the archive being worked on,
    /// so a rejected one is reported as "incorrect" only when they typed it.
    var typedForCurrentArchive = false

    init(_ password: String? = nil) {
        self.password = password.flatMap { $0.isEmpty ? nil : $0 }
    }
}

@MainActor
extension ArchiveModel {
    // MARK: - Finder requests

    /// "Open Archive with NRD7zip": shows the archive in the main window.
    func openArchive(at url: URL) {
        AppActivation.bringToFront()
        performQueued("Opening \(url.lastPathComponent)…") { model in
            model.closeArchive()
            model.selectedFiles = []
            model.archiveURL = url
            try await model.loadContents(of: url)
        }
    }

    /// "Extract Files with NRD7zip…": the Extract window, like Windows 7-Zip's.
    func showExtractWindow(for archives: [URL], paths: [String] = [], fromOpenArchive: Bool = false) {
        guard let first = archives.first else { return }
        AppActivation.bringToFront()
        guard extractRequest == nil, addRequest == nil else {
            MacDialogs.showError("Another NRD7zip window is open. Finish or cancel it first, then try again.")
            return
        }
        let parent = first.deletingLastPathComponent()
        let single = archives.count == 1
        extractRequest = ExtractRequest(
            archives: archives,
            paths: paths,
            fromOpenArchive: fromOpenArchive,
            destination: single
                ? parent.appendingPathComponent(ExtractPlanner.folderName(for: first)).path
                : parent.path,
            eachInOwnFolder: !single,
            options: ExtractOptions.saved(),
            password: ""
        )
    }

    /// Called by the Extract window's Extract button.
    func startExtract(_ request: ExtractRequest) {
        request.options.save()
        let path = (request.destination as NSString).expandingTildeInPath
        let destination = URL(fileURLWithPath: path, isDirectory: true).standardizedFileURL
        var password = request.password.isEmpty ? nil : request.password
        if password == nil, request.fromOpenArchive { password = archivePassword }
        extractArchives(
            request.archives,
            target: .folder(destination, eachInOwnFolder: request.archives.count > 1 && request.eachInOwnFolder),
            options: request.options,
            paths: request.paths,
            password: password,
            fromOpenArchive: request.fromOpenArchive
        )
    }

    /// Extracts each archive in turn. One archive failing, or the person
    /// cancelling its password prompt, skips only that archive; Stop ends all.
    func extractArchives(
        _ archives: [URL],
        target: ExtractTarget,
        options: ExtractOptions = .saved(),
        paths: [String] = [],
        password: String? = nil,
        fromOpenArchive: Bool = false
    ) {
        guard !archives.isEmpty else { return }
        AppActivation.bringToFront()
        AppInfo.log("Extract \(archives.count) archive(s)")
        var options = options
        // "Extract Here" puts the items beside the archive as they are.
        if case .here = target { options.eliminateDuplicateRoot = false }
        performQueued("Extracting…") { model in
            let state = PasswordState(password)
            var extracted: [String] = []
            var skipped: [String] = []
            var failed: [String] = []
            var reveal: [URL] = []

            for (index, archive) in archives.enumerated() {
                try Task.checkCancellation()
                let name = archive.lastPathComponent
                let counter = archives.count > 1 ? "(\(index + 1) of \(archives.count)) " : ""
                model.busyMessage = "\(counter)Extracting \(name)…"
                do {
                    let destination = try model.destination(for: archive, target: target)
                    let output = try await model.extractOne(
                        archive, into: destination, options: options, paths: paths,
                        state: state, counter: counter
                    )
                    extracted.append("\(name) → \(destination.path)\n" + model.summary(of: output))
                    if case .here = target {} else { reveal.append(destination) }
                } catch {
                    if Task.isCancelled { throw CancellationError() }
                    if (error as? SevenZipEngine.EngineError) == .cancelled {
                        skipped.append(name)
                    } else {
                        failed.append("\(name): \(error.localizedDescription)")
                    }
                }
                model.progress = nil
            }

            if fromOpenArchive, state.password != nil { model.archivePassword = state.password }
            var report: [String] = []
            if !extracted.isEmpty { report.append("Extracted:\n" + extracted.joined(separator: "\n\n")) }
            if !skipped.isEmpty { report.append("Skipped (cancelled): " + skipped.joined(separator: ", ")) }
            if !failed.isEmpty { report.append("Failed:\n" + failed.joined(separator: "\n\n")) }
            model.log = report.joined(separator: "\n\n")
            if !failed.isEmpty {
                MacDialogs.showError(
                    failed.count == 1 && archives.count == 1
                        ? failed[0]
                        : "\(failed.count) of \(archives.count) archives could not be extracted.\n\n" + failed.joined(separator: "\n\n")
                )
            }
            if options.showInFinder, !reveal.isEmpty {
                NSWorkspace.shared.activateFileViewerSelecting(Array(Set(reveal)).sorted { $0.path < $1.path })
            }
        }
    }

    /// "Test Archive with NRD7zip" for one or more archives.
    func testArchives(_ archives: [URL]) {
        guard !archives.isEmpty else { return }
        AppActivation.bringToFront()
        performQueued("Testing…") { model in
            let state = PasswordState(model.archiveURL.map { archives.contains($0) } == true ? model.archivePassword : nil)
            var passed: [String] = []
            var failed: [String] = []
            var skipped: [String] = []
            for (index, archive) in archives.enumerated() {
                try Task.checkCancellation()
                let name = archive.lastPathComponent
                let counter = archives.count > 1 ? "(\(index + 1) of \(archives.count)) " : ""
                model.busyMessage = "\(counter)Testing \(name)…"
                state.typedForCurrentArchive = false
                do {
                    let output = try await model.runAsking(
                        ["t", "-bsp1", "-bb0", archive.path], archiveName: name, state: state, showProgress: true
                    )
                    passed.append("\(name): OK\n" + model.summary(of: output))
                } catch {
                    if Task.isCancelled { throw CancellationError() }
                    if (error as? SevenZipEngine.EngineError) == .cancelled {
                        skipped.append(name)
                    } else {
                        failed.append("\(name): \(error.localizedDescription)")
                    }
                }
                model.progress = nil
            }
            var report = passed
            if !skipped.isEmpty { report.append("Not tested (cancelled): " + skipped.joined(separator: ", ")) }
            report.append(contentsOf: failed)
            model.log = "Archive test\n\n" + report.joined(separator: "\n\n")
            if failed.isEmpty, !passed.isEmpty {
                MacDialogs.showInfo(
                    passed.count == 1 ? "There are no errors in “\(archives[0].lastPathComponent)”." : "There are no errors in the \(passed.count) archives.",
                    title: "Test finished"
                )
            } else if !failed.isEmpty {
                MacDialogs.showError("\(failed.count) of \(archives.count) archive(s) have errors.\n\n" + failed.joined(separator: "\n\n"), title: "Test finished")
            }
        }
    }

    /// Windows 7-Zip's Add to "Name.7z" / Add to "Name.zip": creates the
    /// archive next to the items straight away, with default settings.
    func quickAdd(_ items: [URL], format: ArchiveOptions.Format) {
        guard !items.isEmpty else { return }
        AppActivation.bringToFront()
        var options = ArchiveOptions()
        options.format = format
        let folder = items[0].deletingLastPathComponent()
        options.archivePath = folder
            .appendingPathComponent(ArchiveOptions.defaultName(for: items))
            .appendingPathExtension(format.fileExtension)
            .path
        closeArchive()
        createArchive(with: options, items: items, remember: false)
    }

    /// Windows 7-Zip's "Compress to .zip and email": a zip in a temporary
    /// folder, attached to a new message in the default mail app.
    func compressAndEmail(_ items: [URL]) {
        guard !items.isEmpty else { return }
        AppActivation.bringToFront()
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("NRD7zip Email", isDirectory: true)
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        } catch {
            MacDialogs.showError(error.localizedDescription)
            return
        }
        var options = ArchiveOptions()
        options.format = .zip
        options.archivePath = folder
            .appendingPathComponent(ArchiveOptions.defaultName(for: items))
            .appendingPathExtension("zip")
            .path
        createArchive(with: options, items: items, remember: false, then: .email)
    }

    // MARK: - Editing the open archive

    /// Deletes the selected items from the open archive, after asking.
    func deleteSelected() {
        guard let url = archiveURL else { return }
        let paths = selectedPaths()
        guard !paths.isEmpty else { return }
        perform("Deleting from \(url.lastPathComponent)…") { model in
            let what = paths.count == 1 ? "“\(paths[0])”" : "\(paths.count) items"
            guard await MacDialogs.confirm(
                "Delete \(what) from “\(url.lastPathComponent)”?",
                detail: "This changes the archive and cannot be undone.",
                button: "Delete"
            ) else { return }
            model.busyMessage = "Deleting from \(url.lastPathComponent)…"
            let output = try await model.runWithPassword(
                ["d", "-bsp0", url.path, "--"] + paths, archive: url, askFirst: model.isEncrypted
            )
            try await model.loadContents(of: url)
            model.log = "Deleted \(what).\n\n" + model.summary(of: output) + "\n\n" + model.log
        }
    }

    /// The archive's own properties: type, sizes, method, solid, and so on.
    func showProperties() {
        guard let url = archiveURL else { return }
        var lines = archiveProperties
            .filter { $0.key != "Path" }
            .map { "\($0.key): \($0.value)" }
        let files = entries.filter { !$0.isFolder }
        lines.append("Files: \(files.count)")
        lines.append("Folders: \(entries.count - files.count)")
        let total = files.compactMap(\.size).reduce(0, +)
        lines.append("Size: \(ByteCountFormatter.string(fromByteCount: total, countStyle: .file))")
        MacDialogs.showInfo(lines.joined(separator: "\n"), title: url.lastPathComponent)
    }

    // MARK: - Split and combine (Windows 7-Zip File Manager > File menu)

    func splitFile() {
        perform("Choosing a file to split…") { model in
            guard let file = await MacDialogs.chooseFile(title: "Choose a file to split into volumes", prompt: "Split") else { return }
            guard let text = await MacDialogs.askText(
                title: "Split “\(file.lastPathComponent)”",
                message: "Size of each part, for example 100M, 700M or 4092M. The parts are saved next to the file as .001, .002, …",
                defaultValue: "100M",
                choices: ArchiveOptions.volumePresets
            ) else { return }
            guard let size = FileSplitter.parseSize(text) else {
                throw FileSplitter.SplitError.badSize(text)
            }
            model.busyMessage = "Splitting \(file.lastPathComponent)…"
            model.progress = 0
            let parts = try await FileSplitter.runCancellable { flag in
                try FileSplitter.split(file, volumeSize: size, isCancelled: flag.check) { fraction in
                    Task { @MainActor in model.progress = Int(fraction * 100) }
                }
            }
            model.log = "Split \(file.lastPathComponent) into \(parts.count) part(s) of up to \(text)."
            NSWorkspace.shared.activateFileViewerSelecting(parts)
        }
    }

    func combineFiles() {
        perform("Choosing the first part…") { model in
            guard let first = await MacDialogs.chooseFile(title: "Choose the first part (.001) of the files to combine", prompt: "Combine") else { return }
            model.busyMessage = "Combining \(first.lastPathComponent)…"
            model.progress = 0
            let output = try await FileSplitter.runCancellable { flag in
                try FileSplitter.combine(firstVolume: first, isCancelled: flag.check) { fraction in
                    Task { @MainActor in model.progress = Int(fraction * 100) }
                }
            }
            model.log = "Combined the parts into \(output.path)."
            NSWorkspace.shared.activateFileViewerSelecting([output])
        }
    }

    // MARK: - Extraction steps

    private func destination(for archive: URL, target: ExtractTarget) throws -> URL {
        let parent = archive.deletingLastPathComponent()
        switch target {
        case .here:
            return parent
        case .ownFolders:
            return ownFolder(named: ExtractPlanner.folderName(for: archive), in: parent)
        case let .folder(folder, eachInOwnFolder):
            return eachInOwnFolder
                ? ownFolder(named: ExtractPlanner.folderName(for: archive), in: folder)
                : folder
        }
    }

    /// The folder for "Extract to Name/". An existing folder is reused (its
    /// contents are merged, as on Windows); a *file* of that name is not
    /// touched, and "Name 2", "Name 3"… is used instead.
    private func ownFolder(named name: String, in parent: URL) -> URL {
        let fileManager = FileManager.default
        var candidate = parent.appendingPathComponent(name, isDirectory: true)
        var number = 2
        var isFolder: ObjCBool = false
        while fileManager.fileExists(atPath: candidate.path, isDirectory: &isFolder), !isFolder.boolValue {
            candidate = parent.appendingPathComponent("\(name) \(number)", isDirectory: true)
            number += 1
        }
        return candidate
    }

    /// Lists, asks for a password if needed, then extracts one archive.
    private func extractOne(
        _ archive: URL,
        into destination: URL,
        options: ExtractOptions,
        paths: [String],
        state: PasswordState,
        counter: String
    ) async throws -> String {
        let name = archive.lastPathComponent
        state.typedForCurrentArchive = false

        // Listing first tells us whether a password is needed before anything
        // is written, so a zip with encrypted contents is not half extracted.
        let listing = try await runAsking(["l", "-slt", archive.path], archiveName: name, state: state)
        let entries = ArchiveListing.parse(listing)
        if state.password == nil, entries.contains(where: \.isEncrypted) {
            try await askPassword(archiveName: name, wrongPassword: false, state: state)
        }
        try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
        busyMessage = "\(counter)Extracting \(name)…"

        // .tar.gz and friends: unpack the .tar inside too.
        if options.extractInnerTar, paths.isEmpty, ExtractPlanner.isCompressedTar(name),
           entries.count == 1, !entries[0].isFolder, entries[0].path.lowercased().hasSuffix(".tar") {
            let temporary = destination.appendingPathComponent(".nrd7zip-\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: temporary, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: temporary) }
            _ = try await runAsking(
                ["x", "-y", "-bsp1", "-bb0", "-spd", "-aoa", "-o\(temporary.path)", archive.path],
                archiveName: name, state: state, showProgress: true
            )
            let tar = temporary.appendingPathComponent(entries[0].path)
            let tarListing = try await SevenZipEngine.run(["l", "-slt", tar.path])
            let tarEntries = ArchiveListing.parse(tarListing)
            progress = nil
            return try await extractFinal(
                tar, displayName: name, entries: tarEntries, into: destination,
                options: options, paths: [], state: PasswordState(), counter: counter
            )
        }
        return try await extractFinal(
            archive, displayName: name, entries: entries, into: destination,
            options: options, paths: paths, state: state, counter: counter
        )
    }

    private func extractFinal(
        _ archive: URL,
        displayName: String,
        entries: [ArchiveEntry],
        into destination: URL,
        options: ExtractOptions,
        paths: [String],
        state: PasswordState,
        counter: String
    ) async throws -> String {
        let considered = paths.isEmpty ? entries : entries.filter { entry in
            paths.contains { entry.path == $0 || entry.path.hasPrefix($0 + "/") }
        }
        let eliminateRoot = options.eliminateDuplicateRoot
            && ExtractPlanner.rootIsDuplicated(entries: considered, destination: destination)

        var overwrite = options.overwriteMode
        if overwrite == .ask {
            let clashes = ExtractPlanner.conflicts(
                entries: considered, destination: destination, pathMode: options.pathMode,
                eliminateRoot: eliminateRoot, fileExists: { FileManager.default.fileExists(atPath: $0) }
            )
            if clashes.isEmpty {
                // Nothing would be replaced; renaming is the safe choice should
                // something appear meanwhile.
                overwrite = .renameExtracted
            } else {
                busyMessage = "Waiting for your answer…"
                guard let answer = await MacDialogs.askOverwrite(
                    archiveName: displayName, destination: destination, clashes: clashes
                ) else {
                    throw SevenZipEngine.EngineError.cancelled
                }
                overwrite = answer
            }
        }

        busyMessage = "\(counter)Extracting \(displayName)…"
        let arguments = options.arguments(
            archive: archive, destination: destination, overwrite: overwrite,
            paths: paths, eliminateRoot: eliminateRoot
        )
        return try await runAsking(arguments, archiveName: displayName, state: state, showProgress: true)
    }

    /// Runs a 7-Zip command, asking for the password when 7-Zip needs one and
    /// again after a wrong one. Cancelling the prompt throws `cancelled`.
    func runAsking(_ arguments: [String], archiveName: String, state: PasswordState, showProgress: Bool = false) async throws -> String {
        let working = busyMessage
        var report: (@MainActor @Sendable (Int) -> Void)?
        if showProgress {
            report = { [weak self] percent in self?.progress = percent }
        }
        while true {
            try Task.checkCancellation()
            do {
                if showProgress { progress = 0 }
                return try await SevenZipEngine.run(arguments, password: state.password, onProgress: report)
            } catch SevenZipEngine.EngineError.passwordRequired {
                try await askPassword(archiveName: archiveName, wrongPassword: false, state: state)
            } catch SevenZipEngine.EngineError.wrongPassword {
                let typed = state.typedForCurrentArchive
                state.password = nil
                try await askPassword(archiveName: archiveName, wrongPassword: typed, state: state)
            }
            busyMessage = working
        }
    }

    private func askPassword(archiveName: String, wrongPassword: Bool, state: PasswordState) async throws {
        let working = busyMessage
        busyMessage = "Waiting for password…"
        progress = nil
        guard let password = await MacDialogs.askForPassword(archiveName: archiveName, wrongPassword: wrongPassword) else {
            throw SevenZipEngine.EngineError.cancelled
        }
        state.password = password
        state.typedForCurrentArchive = true
        busyMessage = working
    }
}
