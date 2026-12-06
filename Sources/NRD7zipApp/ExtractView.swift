import AppKit
import SwiftUI

/// The Extract window, modelled on Windows 7-Zip's Extract dialog. Opens as a
/// sheet from Finder (Extract Files with NRD7zip…) or from the app's Extract
/// buttons.
struct ExtractView: View {
    let onExtract: (ExtractRequest) -> Void
    let onCancel: () -> Void

    @State private var request: ExtractRequest
    @State private var showPassword = false

    init(request: ExtractRequest, onExtract: @escaping (ExtractRequest) -> Void, onCancel: @escaping () -> Void) {
        _request = State(initialValue: request)
        self.onExtract = onExtract
        self.onCancel = onCancel
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Extract").font(.title2.bold())

            VStack(alignment: .leading, spacing: 4) {
                Text("Extract to:")
                HStack {
                    TextField("Folder", text: $request.destination)
                        .textFieldStyle(.roundedBorder)
                    Button("…") { browse() }
                        .help("Choose the folder to extract to")
                }
                Text(archivesSummary)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .truncationMode(.middle)
            }

            if request.archives.count > 1 {
                Toggle("Extract each archive to its own folder (named after the archive)", isOn: $request.eachInOwnFolder)
            }

            HStack(alignment: .top, spacing: 24) {
                VStack(alignment: .leading, spacing: 10) {
                    Grid(alignment: .leading, horizontalSpacing: 8, verticalSpacing: 10) {
                        GridRow {
                            Text("Path mode:")
                            Picker("Path mode", selection: $request.options.pathMode) {
                                ForEach(ExtractOptions.PathMode.allCases) { Text($0.rawValue).tag($0) }
                            }
                            .labelsHidden()
                        }
                        GridRow {
                            Text("Overwrite mode:")
                            Picker("Overwrite mode", selection: $request.options.overwriteMode) {
                                ForEach(ExtractOptions.OverwriteMode.allCases) { Text($0.rawValue).tag($0) }
                            }
                            .labelsHidden()
                        }
                    }
                    Toggle("Eliminate duplication of root folder", isOn: $request.options.eliminateDuplicateRoot)
                        .disabled(request.options.pathMode != .full)
                        .help("Photos.zip holding a Photos folder gives Photos/a.jpg, not Photos/Photos/a.jpg")
                    Toggle("Also extract the .tar inside .tar.gz, .tgz, .tar.xz…", isOn: $request.options.extractInnerTar)
                    Toggle("Show the extracted files in Finder", isOn: $request.options.showInFinder)
                }
                .frame(width: 380, alignment: .leading)

                VStack(alignment: .leading, spacing: 6) {
                    Text("Password")
                    Group {
                        if showPassword {
                            TextField("Only if the archive has one", text: $request.password)
                        } else {
                            SecureField("Only if the archive has one", text: $request.password)
                        }
                    }
                    .textFieldStyle(.roundedBorder)
                    Toggle("Show password", isOn: $showPassword)
                    Text("Leave it empty and NRD7zip asks when an archive needs one.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(width: 240, alignment: .leading)
            }

            HStack {
                if let problem {
                    Label(problem, systemImage: "exclamationmark.triangle.fill")
                        .font(.callout)
                        .foregroundStyle(.orange)
                }
                Spacer()
                Button("Cancel") { onCancel() }
                    .keyboardShortcut(.cancelAction)
                Button("Extract") { onExtract(request) }
                    .keyboardShortcut(.defaultAction)
                    .disabled(problem != nil)
            }
        }
        .padding(20)
        .frame(width: 690)
    }

    private var archivesSummary: String {
        let names = request.archives.prefix(4).map(\.lastPathComponent).joined(separator: ", ")
        let more = request.archives.count > 4 ? " and \(request.archives.count - 4) more" : ""
        let what = request.paths.isEmpty ? "" : " (\(request.paths.count) selected item(s))"
        return "\(request.archives.count == 1 ? "Archive" : "\(request.archives.count) archives"): \(names)\(more)\(what)"
    }

    private var problem: String? {
        let path = (request.destination.trimmingCharacters(in: .whitespaces) as NSString).expandingTildeInPath
        if path.isEmpty { return "Choose a folder to extract to." }
        if !path.hasPrefix("/") { return "Type a full folder path, starting with / or ~." }
        var isFolder: ObjCBool = false
        if FileManager.default.fileExists(atPath: path, isDirectory: &isFolder), !isFolder.boolValue {
            return "That path is a file, not a folder."
        }
        return nil
    }

    private func browse() {
        let path = (request.destination as NSString).expandingTildeInPath
        let current = URL(fileURLWithPath: path.isEmpty ? NSHomeDirectory() : path)
        Task { @MainActor in
            if let chosen = await MacDialogs.chooseExtractFolder(current: current) {
                request.destination = chosen.path
            }
        }
    }
}
