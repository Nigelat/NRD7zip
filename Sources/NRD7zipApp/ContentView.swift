import AppKit
import SwiftUI

@MainActor
struct ContentView: View {
    @StateObject private var model = ArchiveModel()
    @State private var showingCreateOptions = false

    var body: some View {
        VStack(spacing: 0) {
            header
            toolbar
            Divider()
            GeometryReader { geometry in
                if geometry.size.width >= 760 {
                    HStack(spacing: 0) {
                        mainPanel
                        Divider()
                        outputPanel.frame(width: 250)
                    }
                } else {
                    VStack(spacing: 0) {
                        mainPanel
                        Divider()
                        outputPanel.frame(height: 110)
                    }
                }
            }
            Divider()
            statusBar
        }
        .frame(minWidth: 560, minHeight: 420)
        .background(Color(nsColor: .windowBackgroundColor))
        .sheet(isPresented: $showingCreateOptions) {
            createOptionsSheet
        }
    }

    // MARK: - Header and toolbar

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
            if model.isBusy { ProgressView().controlSize(.small) }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .fixedSize(horizontal: false, vertical: true)
    }

    private var toolbar: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
                Button("Add Files…", systemImage: "plus") { model.addFiles() }
                Button("Open Archive…", systemImage: "folder") { model.openArchive() }
                    .keyboardShortcut("o", modifiers: .command)
                extractButton(compact: false)
                createButton
                archiveActionsMenu
                Spacer(minLength: 4)
                formatPicker
            }
            HStack(spacing: 8) {
                Button("Add", systemImage: "plus") { model.addFiles() }
                    .help("Add files or folders")
                Button("Open", systemImage: "folder") { model.openArchive() }
                    .help("Open an archive")
                extractButton(compact: true)
                createButton
                archiveActionsMenu
                Spacer(minLength: 2)
                formatPicker
            }
        }
        .buttonStyle(.bordered)
        .disabled(model.isBusy)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    private func extractButton(compact: Bool) -> some View {
        let hasSelection = !model.selection.isEmpty
        let title = compact ? "Extract" : (hasSelection ? "Extract Selected…" : "Extract All…")
        return Button {
            model.extract(onlySelection: hasSelection)
        } label: {
            Label(title, systemImage: "arrow.down.doc")
        }
        .disabled(!model.hasArchive)
        .help(hasSelection ? "Extract the selected items to a folder" : "Extract the whole archive to a folder")
    }

    private var createButton: some View {
        Button("Create…", systemImage: "archivebox") {
            showingCreateOptions = true
        }
        .disabled(model.selectedFiles.isEmpty)
        .help("Create an archive and choose password options")
    }

    private var archiveActionsMenu: some View {
        Menu {
            Button("Extract Selected…", systemImage: "arrow.down.doc") { model.extract(onlySelection: true) }
                .disabled(!model.hasArchive || model.selection.isEmpty)
            Button("Extract All…", systemImage: "arrow.down.doc.fill") { model.extract(onlySelection: false) }
                .disabled(!model.hasArchive)
            Divider()
            Button("Reload Contents", systemImage: "arrow.clockwise") { model.reload() }
                .disabled(!model.hasArchive)
            Button("Enter Archive Password…", systemImage: "key") { model.enterPassword() }
                .disabled(!model.hasArchive)
            Button("Test Archive", systemImage: "checkmark.shield") { model.testArchive() }
                .disabled(!model.hasArchive)
            Divider()
            Button("Clear Files to Archive", systemImage: "minus") { model.removeAllFiles() }
                .disabled(model.selectedFiles.isEmpty)
        } label: {
            Label("More", systemImage: "ellipsis.circle")
        }
    }

    private var formatPicker: some View {
        Picker("Format", selection: $model.archiveFormat) {
            ForEach(ArchiveModel.formats, id: \.self) { Text($0.uppercased()).tag($0) }
        }
        .frame(width: 105)
        .help("Format used when creating a new archive")
    }

    // MARK: - Create sheet

    private var createOptionsSheet: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Create Archive")
                .font(.title2.bold())
            Form {
                Picker("Archive format", selection: $model.archiveFormat) {
                    ForEach(ArchiveModel.formats, id: \.self) { Text($0.uppercased()).tag($0) }
                }
                SecureField("Password (optional)", text: $model.createPassword)
                SecureField("Confirm password", text: $model.confirmPassword)
                if model.archiveFormat == "7z" {
                    Toggle("Encrypt file names", isOn: $model.encryptFileNames)
                        .disabled(model.createPassword.isEmpty)
                }
            }
            if passwordsDiffer {
                Label("Passwords do not match.", systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
            Text("A password protects archive contents. File-name encryption is available for 7z archives only. TAR archives cannot be encrypted.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button("Cancel") { showingCreateOptions = false }
                    .keyboardShortcut(.cancelAction)
                Button("Continue…") {
                    showingCreateOptions = false
                    // Start on the next main-actor turn so the SwiftUI sheet has begun
                    // closing; AppKit queues the save panel behind it if needed.
                    Task { @MainActor in model.createArchive() }
                }
                .keyboardShortcut(.defaultAction)
                .disabled(passwordsDiffer || (model.archiveFormat == "tar" && !model.createPassword.isEmpty))
            }
        }
        .padding(22)
        .frame(width: 440)
    }

    private var passwordsDiffer: Bool {
        !model.createPassword.isEmpty && model.createPassword != model.confirmPassword
    }

    // MARK: - Main panel

    @ViewBuilder
    private var mainPanel: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(model.hasArchive ? "Archive contents" : "Files to archive")
                    .font(.headline)
                if model.isEncrypted {
                    Image(systemName: "lock.fill")
                        .foregroundStyle(.secondary)
                        .help("Password-protected archive")
                }
                Spacer()
                if model.hasArchive && !model.entries.isEmpty {
                    Text(model.selection.isEmpty
                         ? "\(model.entries.count) items"
                         : "\(model.selection.count) of \(model.entries.count) selected")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else if !model.selectedFiles.isEmpty {
                    Text("\(model.selectedFiles.count) selected")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(12)

            if model.hasArchive {
                archiveTable
            } else if model.selectedFiles.isEmpty {
                emptyState
            } else {
                filesToArchiveList
            }
        }
        .frame(minWidth: 280, maxWidth: .infinity, maxHeight: .infinity)
    }

    private var archiveTable: some View {
        Table(model.entries, selection: $model.selection) {
            TableColumn("Name") { entry in
                Label {
                    Text(entry.path).lineLimit(1).truncationMode(.middle)
                } icon: {
                    Image(systemName: entry.isFolder ? "folder" : "doc")
                }
                .help(entry.path)
            }
            TableColumn("Size") { entry in
                Text(entry.displaySize)
                    .monospacedDigit()
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .width(min: 60, ideal: 80, max: 120)
            TableColumn("Modified", value: \.modified)
                .width(min: 100, ideal: 130, max: 170)
            TableColumn("") { entry in
                if entry.isEncrypted {
                    Image(systemName: "lock.fill").foregroundStyle(.secondary)
                }
            }
            .width(18)
        }
        .disabled(model.isBusy)
    }

    private var emptyState: some View {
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
    }

    private var filesToArchiveList: some View {
        List {
            ForEach(model.selectedFiles, id: \.path) { file in
                Label(file.lastPathComponent, systemImage: isDirectory(file) ? "folder" : "doc")
                    .lineLimit(1)
                    .help(file.path)
            }
            .onDelete { model.selectedFiles.remove(atOffsets: $0) }
        }
        .listStyle(.inset)
    }

    // MARK: - Activity and status

    private var outputPanel: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Activity").font(.headline)
            ScrollView {
                Text(model.log)
                    .font(.system(.caption, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(8)
            }
            .background(Color(nsColor: .textBackgroundColor))
            .clipShape(RoundedRectangle(cornerRadius: 6))
        }
        .padding(10)
        .frame(maxHeight: .infinity)
    }

    private var statusBar: some View {
        HStack {
            Circle()
                .fill(model.isBusy ? Color.orange : Color.green)
                .frame(width: 8, height: 8)
            Text(model.busyMessage ?? "Ready")
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
            if model.isBusy {
                Button("Stop") { model.cancel() }
                    .controlSize(.small)
                    .keyboardShortcut(".", modifiers: .command)
            }
            Spacer()
            if let archiveURL = model.archiveURL {
                Text(archiveURL.lastPathComponent).font(.caption).lineLimit(1)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
    }

    private func isDirectory(_ url: URL) -> Bool {
        (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
    }
}
