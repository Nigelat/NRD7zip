import AppKit
import SwiftUI

struct ContentView: View {
    @State private var selectedFiles: [URL] = []
    @State private var archiveURL: URL?
    @State private var archiveContents = ""
    @State private var statusMessage = "Choose files to create an archive, or open an existing archive."
    @State private var errorMessage: String?
    @State private var isRunning = false
    @State private var archiveFormat = "7z"
    @State private var pendingExtraction: URL?

    private let formats = ["7z", "zip", "tar"]

    var body: some View {
        VStack(spacing: 0) {
            header
            toolbar
            Divider()
            HStack(spacing: 0) {
                fileList
                Divider()
                outputPanel
            }
            Divider()
            statusBar
        }
        .frame(minWidth: 760, minHeight: 520)
        .background(Color(nsColor: .windowBackgroundColor))
        .alert("NRD7zip", isPresented: Binding(
            get: { errorMessage != nil },
            set: { if !$0 { errorMessage = nil } }
        )) {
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
    }

    private var header: some View {
        HStack(spacing: 14) {
            Image(systemName: "archivebox.fill")
                .font(.system(size: 34))
                .foregroundStyle(.tint)
            VStack(alignment: .leading, spacing: 3) {
                Text("NRD7zip").font(.title2.bold())
                Text("Create, browse, test, and extract archives")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if isRunning { ProgressView().controlSize(.small) }
        }
        .padding(18)
    }

    private var toolbar: some View {
        HStack(spacing: 10) {
            Button("Add Files…", systemImage: "plus") { addFiles() }
                .keyboardShortcut("o", modifiers: .command)
            Button("Open Archive…", systemImage: "folder") { openArchive() }
            Button("Create Archive…", systemImage: "archivebox") { createArchive() }
                .disabled(selectedFiles.isEmpty || isRunning)
            Menu("More", systemImage: "ellipsis.circle") {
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
            Spacer()
            Picker("Format", selection: $archiveFormat) {
                ForEach(formats, id: \.self) { Text($0.uppercased()).tag($0) }
            }
            .frame(width: 120)
            .help("Format used when creating a new archive")
        }
        .buttonStyle(.bordered)
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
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
                    Text("Nothing selected")
                        .font(.headline)
                    Text("Add files or folders, or open an archive to browse it.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(24)
            } else if archiveURL != nil {
                ScrollView {
                    Text(archiveContents.isEmpty ? "Choose “List Contents” from More to view archive entries." : archiveContents)
                        .font(.system(.caption, design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(12)
                }
                .contextMenu {
                    Button("List Contents") { listArchive() }
                }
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
        .frame(minWidth: 300, maxWidth: .infinity, maxHeight: .infinity)
    }

    private var outputPanel: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Activity").font(.headline)
            ScrollView {
                Text(statusMessage)
                    .font(.system(.body, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(10)
            }
            .background(Color(nsColor: .textBackgroundColor))
            .clipShape(RoundedRectangle(cornerRadius: 6))
        }
        .padding(12)
        .frame(width: 270)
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
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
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
        statusMessage = "Added \(newFiles.count) item(s). Choose Create Archive to continue."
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
        listArchive()
    }

    private func createArchive() {
        guard !selectedFiles.isEmpty else { return }
        let panel = NSSavePanel()
        panel.title = "Create an archive"
        panel.nameFieldStringValue = "Archive.\(archiveFormat)"
        panel.canCreateDirectories = true
        panel.isExtensionHidden = false
        guard panel.runModal() == .OK, let destination = panel.url else { return }
        let outputURL = destination.pathExtension.lowercased() == archiveFormat
            ? destination
            : destination.appendingPathExtension(archiveFormat)
        let inputs = selectedFiles.map(\.path)
        runOperation("Creating \(outputURL.lastPathComponent)…", arguments: ["a", "-t\(archiveFormat)", outputURL.path] + inputs) { output in
            archiveURL = outputURL
            archiveContents = ""
            statusMessage = output.isEmpty ? "Created \(outputURL.path)" : output
        }
    }

    private func listArchive() {
        guard let archiveURL else { return }
        runOperation("Reading \(archiveURL.lastPathComponent)…", arguments: ["l", "-slt", archiveURL.path]) { output in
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
        runOperation("Extracting to \(destination.path)…", arguments: ["x", archive.path, "-o\(destination.path)", "-y"]) { output in
            statusMessage = output.isEmpty ? "Extraction finished in \(destination.path)" : output
        }
    }

    private func testArchive() {
        guard let archiveURL else { return }
        runOperation("Testing \(archiveURL.lastPathComponent)…", arguments: ["t", archiveURL.path]) { output in
            statusMessage = output.isEmpty ? "Archive test passed." : output
        }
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
