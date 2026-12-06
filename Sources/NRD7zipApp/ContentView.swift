import AppKit
import SwiftUI

struct ContentView: View {
    private enum ActiveSheet: String, Identifiable {
        case createOptions
        case archivePassword

        var id: String { rawValue }
    }

    @State private var selectedFiles: [URL] = []
    @State private var archiveURL: URL?
    @State private var archiveContents = ""
    @State private var statusMessage = "Choose files to create an archive, or open an existing archive."
    @State private var errorMessage: String?
    @State private var isRunning = false
    @State private var archiveFormat = "7z"
    @State private var archivePassword = ""
    @State private var passwordEntry = ""
    @State private var confirmPassword = ""
    @State private var encryptFileNames = false
    @State private var activeSheet: ActiveSheet?
    @State private var pendingExtraction: URL?

    private let formats = ["7z", "zip", "tar"]

    var body: some View {
        VStack(spacing: 0) {
            header
            toolbar
            Divider()
            GeometryReader { geometry in
                if geometry.size.width >= 760 {
                    HStack(spacing: 0) {
                        fileList
                        Divider()
                        outputPanel
                    }
                } else {
                    VStack(spacing: 0) {
                        fileList
                        Divider()
                        outputPanel.frame(height: 110)
                    }
                }
            }
            Divider()
            statusBar
        }
        .frame(minWidth: 520, minHeight: 400)
        .background(Color(nsColor: .windowBackgroundColor))
        .alert("NRD7zip", isPresented: Binding(
            get: { errorMessage != nil },
            set: { if !$0 { errorMessage = nil } }
        )) {
            if archiveURL != nil {
                Button("Enter Archive Password…") {
                    errorMessage = nil
                    passwordEntry = ""
                    // Wait for the alert to finish dismissing before presenting
                    // the secure entry sheet; overlapping macOS presentations can crash.
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                        activeSheet = .archivePassword
                    }
                }
            }
            Button("OK", role: .cancel) { errorMessage = nil }
        } message: {
            Text(errorMessage ?? "An unexpected error occurred.")
        }
        .confirmationDialog(
            "Extract this archive?",
            isPresented: Binding(
                get: { pendingExtraction != nil },
                set: { if !$0 { pendingExtraction = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Choose Destination…") {
                guard let archive = pendingExtraction else { return }
                pendingExtraction = nil
                extract(archive)
            }
            Button("Cancel", role: .cancel) { pendingExtraction = nil }
        } message: {
            Text("NRD7zip will extract the archive to a folder you choose. Files with matching names may be replaced.")
        }
        .sheet(item: $activeSheet) { sheet in
            switch sheet {
            case .createOptions:
                createOptionsSheet
            case .archivePassword:
                archivePasswordSheet
            }
        }
    }

    private var header: some View {
        HStack(spacing: 12) {
            Image(systemName: "archivebox.fill")
                .font(.system(size: 30))
                .foregroundStyle(.tint)
            VStack(alignment: .leading, spacing: 2) {
                Text("NRD7zip").font(.title2.bold())
                Text("Create, browse, test, and extract archives")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            Spacer(minLength: 4)
            if isRunning { ProgressView().controlSize(.small) }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .fixedSize(horizontal: false, vertical: true)
    }

    private var toolbar: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
                Button("Add Files…", systemImage: "plus") { addFiles() }
                    .keyboardShortcut("o", modifiers: .command)
                Button("Open Archive…", systemImage: "folder") { openArchive() }
                createButton
                archiveActionsMenu
                Spacer(minLength: 4)
                formatPicker
            }
            HStack(spacing: 8) {
                Button("Add", systemImage: "plus") { addFiles() }
                    .help("Add files or folders")
                Button("Open", systemImage: "folder") { openArchive() }
                    .help("Open an archive")
                createButton
                archiveActionsMenu
                Spacer(minLength: 2)
                formatPicker
            }
        }
        .buttonStyle(.bordered)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    private var createButton: some View {
        Button("Create…", systemImage: "archivebox") {
            activeSheet = .createOptions
        }
        .disabled(selectedFiles.isEmpty || isRunning)
        .help("Create an archive and choose password options")
    }

    private var archiveActionsMenu: some View {
        Menu("More", systemImage: "ellipsis.circle") {
            Button("List Contents", systemImage: "list.bullet") { listArchive() }
                .disabled(archiveURL == nil || isRunning)
            Button("Enter Archive Password…", systemImage: "key") {
                passwordEntry = archivePassword
                activeSheet = .archivePassword
            }
            .disabled(archiveURL == nil || isRunning)
            Button("Extract…", systemImage: "arrow.down.doc") {
                guard let archiveURL else { openArchive(); return }
                pendingExtraction = archiveURL
            }
            .disabled(isRunning)
            Button("Test Archive", systemImage: "checkmark.shield") { testArchive() }
                .disabled(archiveURL == nil || isRunning)
            Button("Remove Selected Files", systemImage: "minus") { selectedFiles.removeAll() }
                .disabled(selectedFiles.isEmpty || isRunning)
        }
    }

    private var formatPicker: some View {
        Picker("Format", selection: $archiveFormat) {
            ForEach(formats, id: \.self) { Text($0.uppercased()).tag($0) }
        }
        .frame(width: 105)
        .help("Format used when creating a new archive")
    }

    private var createOptionsSheet: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Create Archive")
                .font(.title2.bold())
            Form {
                Picker("Archive format", selection: $archiveFormat) {
                    ForEach(formats, id: \.self) { Text($0.uppercased()).tag($0) }
                }
                SecureField("Password (optional)", text: $archivePassword)
                SecureField("Confirm password", text: $confirmPassword)
                if archiveFormat == "7z" {
                    Toggle("Encrypt file names", isOn: $encryptFileNames)
                        .disabled(archivePassword.isEmpty)
                }
            }
            if !archivePassword.isEmpty && archivePassword != confirmPassword {
                Label("Passwords do not match.", systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
            Text("A password protects archive contents. File-name encryption is available for 7z archives only.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button("Cancel") { activeSheet = nil }
                    .keyboardShortcut(.cancelAction)
                Button("Continue…") {
                    activeSheet = nil
                    chooseArchiveDestination()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(!archivePassword.isEmpty && archivePassword != confirmPassword)
            }
        }
        .padding(22)
        .frame(width: 440)
    }

    private var archivePasswordSheet: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Password-Protected Archive")
                .font(.title2.bold())
            Text("Enter the archive password to list, test, or extract its contents. The password is kept only while the app is open.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            SecureField("Archive password", text: $passwordEntry)
                .textFieldStyle(.roundedBorder)
            HStack {
                Spacer()
                Button("Cancel") {
                    passwordEntry = ""
                    activeSheet = nil
                }
                .keyboardShortcut(.cancelAction)
                Button("Use Password") {
                    archivePassword = passwordEntry
                    passwordEntry = ""
                    activeSheet = nil
                    listArchive()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(passwordEntry.isEmpty)
            }
        }
        .padding(22)
        .frame(width: 420)
    }

    private var fileList: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(archiveURL == nil ? "Files to archive" : "Current archive")
                    .font(.headline)
                Spacer()
                if !selectedFiles.isEmpty {
                    Text("\(selectedFiles.count) selected")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(12)

            if archiveURL == nil && selectedFiles.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "doc.zipper")
                        .font(.system(size: 34))
                        .foregroundStyle(.secondary)
                    Text("Nothing selected").font(.headline)
                    Text("Add files or folders, or open an archive to browse it.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(20)
            } else if archiveURL != nil {
                ScrollView {
                    Text(archiveContents.isEmpty ? "Choose “List Contents” from More to view archive entries." : archiveContents)
                        .font(.system(.caption, design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(12)
                }
                .contextMenu { Button("List Contents") { listArchive() } }
            } else {
                List {
                    ForEach(selectedFiles, id: \.path) { file in
                        Label(file.lastPathComponent, systemImage: isDirectory(file) ? "folder" : "doc")
                            .lineLimit(1)
                            .help(file.path)
                    }
                    .onDelete { selectedFiles.remove(atOffsets: $0) }
                }
                .listStyle(.inset)
            }
        }
        .frame(minWidth: 280, maxWidth: .infinity, maxHeight: .infinity)
    }

    private var outputPanel: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Activity").font(.headline)
            ScrollView {
                Text(statusMessage)
                    .font(.system(.caption, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(8)
            }
            .background(Color(nsColor: .textBackgroundColor))
            .clipShape(RoundedRectangle(cornerRadius: 6))
        }
        .padding(10)
        .frame(width: 250)
        .frame(maxHeight: .infinity)
    }

    private var statusBar: some View {
        HStack {
            Circle()
                .fill(isRunning ? Color.orange : Color.green)
                .frame(width: 8, height: 8)
            Text(isRunning ? "Working…" : "Ready")
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer()
            if let archiveURL { Text(archiveURL.lastPathComponent).font(.caption).lineLimit(1) }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
    }

    private func addFiles() {
        let panel = NSOpenPanel()
        panel.title = "Choose files or folders to archive"
        panel.prompt = "Add"
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        guard panel.runModal() == .OK else { return }
        let newFiles = panel.urls.filter { !selectedFiles.contains($0) }
        selectedFiles.append(contentsOf: newFiles)
        archiveURL = nil
        archiveContents = ""
        archivePassword = ""
        statusMessage = "Added \(newFiles.count) item(s). Choose Create to continue."
    }

    private func openArchive() {
        let panel = NSOpenPanel()
        panel.title = "Open an archive"
        panel.prompt = "Open"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        archiveURL = url
        archiveContents = ""
        selectedFiles = []
        archivePassword = ""
        listArchive()
    }

    private func chooseArchiveDestination() {
        let panel = NSSavePanel()
        panel.title = "Create an archive"
        panel.nameFieldStringValue = "Archive.\(archiveFormat)"
        panel.canCreateDirectories = true
        panel.isExtensionHidden = false
        guard panel.runModal() == .OK, let destination = panel.url else { return }
        let outputURL = destination.pathExtension.lowercased() == archiveFormat
            ? destination
            : destination.appendingPathExtension(archiveFormat)
        var arguments = ["a", "-t\(archiveFormat)", outputURL.path]
        if !archivePassword.isEmpty {
            arguments.append("-p\(archivePassword)")
            if archiveFormat == "7z" && encryptFileNames {
                arguments.append("-mhe=on")
            }
        }
        arguments.append(contentsOf: selectedFiles.map(\.path))
        runOperation("Creating \(outputURL.lastPathComponent)…", arguments: arguments) { output in
            archiveURL = outputURL
            archiveContents = ""
            statusMessage = output.isEmpty ? "Created \(outputURL.path)" : output
            clearCreatePassword()
        }
    }

    private func listArchive() {
        guard let archiveURL else { return }
        var arguments = ["l", "-slt"]
        arguments.append(contentsOf: passwordArguments)
        arguments.append(archiveURL.path)
        runOperation("Reading \(archiveURL.lastPathComponent)…", arguments: arguments) { output in
            archiveContents = output.isEmpty ? "The archive contains no entries." : output
            statusMessage = "Archive contents loaded."
        }
    }

    private func extract(_ archive: URL) {
        let panel = NSOpenPanel()
        panel.title = "Choose where to extract files"
        panel.prompt = "Extract Here"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let destination = panel.url else { return }
        var arguments = ["x"]
        arguments.append(contentsOf: passwordArguments)
        arguments.append(contentsOf: [archive.path, "-o\(destination.path)", "-y"])
        runOperation("Extracting to \(destination.path)…", arguments: arguments) { output in
            statusMessage = output.isEmpty ? "Extraction finished in \(destination.path)" : output
        }
    }

    private func testArchive() {
        guard let archiveURL else { return }
        var arguments = ["t"]
        arguments.append(contentsOf: passwordArguments)
        arguments.append(archiveURL.path)
        runOperation("Testing \(archiveURL.lastPathComponent)…", arguments: arguments) { output in
            statusMessage = output.isEmpty ? "Archive test passed." : output
        }
    }

    private var passwordArguments: [String] {
        archivePassword.isEmpty ? [] : ["-p\(archivePassword)"]
    }

    private func clearCreatePassword() {
        archivePassword = ""
        confirmPassword = ""
        encryptFileNames = false
    }

    private func runOperation(
        _ message: String,
        arguments: [String],
        onSuccess: @escaping (String) -> Void
    ) {
        guard !isRunning else { return }
        isRunning = true
        statusMessage = message
        Task {
            do {
                let output = try await SevenZipEngine.run(arguments)
                onSuccess(output)
            } catch {
                errorMessage = error.localizedDescription
                statusMessage = "Operation failed. See the error message."
            }
            isRunning = false
        }
    }

    private func isDirectory(_ url: URL) -> Bool {
        (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
    }
}
