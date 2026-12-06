import AppKit
import SwiftUI

/// The "Add to Archive" window, modelled on 7-Zip's Windows dialog. It opens
/// as a sheet after files are added (from the app or from Finder). Create
/// builds the archive with these settings; Cancel closes it and keeps the files
/// in the list so the window can be opened again with Create….
struct AddToArchiveView: View {
    let items: [URL]
    let onCreate: (ArchiveOptions) -> Void
    let onCancel: () -> Void

    @State private var options: ArchiveOptions
    @State private var showPassword = false
    @State private var confirmingDelete = false

    private let cpuCount = max(1, ProcessInfo.processInfo.activeProcessorCount)

    init(items: [URL], options: ArchiveOptions, onCreate: @escaping (ArchiveOptions) -> Void, onCancel: @escaping () -> Void) {
        self.items = items
        self.onCreate = onCreate
        self.onCancel = onCancel
        _options = State(initialValue: options)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Add to Archive").font(.title2.bold())
            archiveRow
            HStack(alignment: .top, spacing: 24) {
                leftColumn.frame(width: 360)
                rightColumn.frame(width: 340)
            }
            footer
        }
        .padding(20)
        .frame(width: 770)
        .onChange(of: options.format) { newFormat in
            replaceExtension(with: newFormat.fileExtension)
            if !newFormat.encryptionMethods.isEmpty, !newFormat.encryptionMethods.contains(options.encryption) {
                options.encryption = newFormat.encryptionMethods[0]
            }
        }
        .onChange(of: options.effectiveMethod) { method in
            if let size = options.dictionarySize, !(method?.dictionarySizes.contains(size) ?? false) {
                options.dictionarySize = nil
            }
            if let word = options.wordSize, !(method?.wordSizes.contains(word) ?? false) {
                options.wordSize = nil
            }
        }
        .alert("Delete the original files?", isPresented: $confirmingDelete) {
            Button("Create and Delete Originals", role: .destructive) { create() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("After the archive is created successfully, 7-Zip deletes the \(items.count) item(s) you added. They are not moved to the Trash.")
        }
    }

    // MARK: - Archive name

    private var archiveRow: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Archive:")
            HStack {
                TextField("Archive name or full path", text: $options.archivePath)
                    .textFieldStyle(.roundedBorder)
                Button("…") { browse() }
                    .help("Choose where to save the archive")
            }
            Text(itemsSummary)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
        }
    }

    private var itemsSummary: String {
        let names = items.prefix(4).map(\.lastPathComponent).joined(separator: ", ")
        let more = items.count > 4 ? " and \(items.count - 4) more" : ""
        return "\(items.count) item(s) to add: \(names)\(more)"
    }

    // MARK: - Left column: format and compression

    private var leftColumn: some View {
        Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 9) {
            row("Archive format:") {
                Picker("Archive format", selection: $options.format) {
                    ForEach(ArchiveOptions.Format.allCases) { format in
                        Text(format.title).tag(format)
                            .disabled(format.isSingleFileOnly && items.count != 1)
                    }
                }
            }
            row("Compression level:") {
                Picker("Compression level", selection: $options.level) {
                    ForEach(ArchiveOptions.levels, id: \.value) { Text($0.title).tag($0.value) }
                }
                .disabled(!options.canChooseLevel)
            }
            row("Compression method:") {
                Picker("Compression method", selection: methodBinding) {
                    if options.effectiveMethod == nil { Text("—").tag(ArchiveOptions.Method?.none) }
                    ForEach(options.format.methods) { Text($0.rawValue).tag(ArchiveOptions.Method?.some($0)) }
                }
                .disabled(!options.canChooseMethod)
            }
            row("\(options.effectiveMethod?.dictionaryTitle ?? "Dictionary size"):") {
                Picker("Dictionary size", selection: $options.dictionarySize) {
                    Text("Auto").tag(Int64?.none)
                    ForEach(options.effectiveMethod?.dictionarySizes ?? [], id: \.self) {
                        Text(ArchiveOptions.sizeTitle($0)).tag(Int64?.some($0))
                    }
                }
                .disabled(!options.canChooseDictionary)
            }
            row("\(options.effectiveMethod?.wordSizeTitle ?? "Word size"):") {
                Picker("Word size", selection: $options.wordSize) {
                    Text("Auto").tag(Int?.none)
                    ForEach(options.effectiveMethod?.wordSizes ?? [], id: \.self) { Text("\($0)").tag(Int?.some($0)) }
                }
                .disabled(!options.canChooseWordSize)
            }
            row("Solid block size:") {
                Picker("Solid block size", selection: $options.solidBlockSize) {
                    Text("Auto").tag(Int64?.none)
                    ForEach(ArchiveOptions.solidBlockSizes, id: \.self) { size in
                        Text(size == 0 ? "Non-solid" : size == -1 ? "Solid" : ArchiveOptions.sizeTitle(size)).tag(Int64?.some(size))
                    }
                }
                .disabled(!options.canChooseSolid)
            }
            row("Number of CPU threads:") {
                HStack {
                    Picker("Number of CPU threads", selection: $options.threads) {
                        Text("Auto").tag(Int?.none)
                        ForEach(1...cpuCount, id: \.self) { Text("\($0)").tag(Int?.some($0)) }
                    }
                    .disabled(!options.canChooseThreads)
                    Text("/ \(cpuCount)").foregroundStyle(.secondary).fixedSize()
                }
            }
            row("Memory usage for compressing:") {
                Picker("Memory usage", selection: $options.memoryPercent) {
                    Text("Auto").tag(Int?.none)
                    ForEach(ArchiveOptions.memoryPercents, id: \.self) { Text("\($0)%").tag(Int?.some($0)) }
                }
                .disabled(!options.canChooseMemory)
            }
            row("Memory for decompressing:") {
                Text(decompressMemory).foregroundStyle(.secondary)
            }
            GridRow {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Split to volumes, bytes:")
                    HStack(spacing: 4) {
                        TextField("No splitting (for example 100M or 4092M)", text: $options.volumeSize)
                            .textFieldStyle(.roundedBorder)
                        Menu {
                            Button("Do not split") { options.volumeSize = "" }
                            Divider()
                            ForEach(ArchiveOptions.volumePresets, id: \.self) { preset in
                                Button(preset) { options.volumeSize = preset }
                            }
                        } label: {
                            Image(systemName: "chevron.down")
                        }
                        .menuStyle(.borderlessButton)
                        .fixedSize()
                    }
                    Text("Parameters:").padding(.top, 4)
                    TextField("For example: x=9 mt=4 (each becomes -mx=9 -mmt=4)", text: $options.parameters)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(.body, design: .monospaced))
                }
                .gridCellColumns(2)
            }
        }
    }

    private var methodBinding: Binding<ArchiveOptions.Method?> {
        Binding(
            get: { options.effectiveMethod },
            set: { options.method = $0 }
        )
    }

    /// LZMA-family decompression needs roughly the dictionary size in memory.
    private var decompressMemory: String {
        guard let method = options.effectiveMethod else { return "minimal" }
        switch method {
        case .lzma, .lzma2:
            guard let dictionary = options.dictionarySize else { return "depends on the dictionary size" }
            return "about " + ArchiveOptions.sizeTitle(dictionary)
        case .ppmd:
            guard let memory = options.dictionarySize else { return "same as the model memory" }
            return "about " + ArchiveOptions.sizeTitle(memory)
        case .bzip2, .deflate, .deflate64:
            return "a few MB"
        }
    }

    // MARK: - Right column: modes, options and encryption

    private var rightColumn: some View {
        VStack(alignment: .leading, spacing: 12) {
            Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 9) {
                row("Update mode:") {
                    Picker("Update mode", selection: $options.updateMode) {
                        ForEach(ArchiveOptions.UpdateMode.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .disabled(!options.canChooseUpdateMode)
                    .help("Applies when adding to an archive that already exists")
                }
                row("Path mode:") {
                    Picker("Path mode", selection: $options.pathMode) {
                        ForEach(ArchiveOptions.PathMode.allCases) { Text($0.rawValue).tag($0) }
                    }
                }
            }

            GroupBox("Options") {
                VStack(alignment: .leading, spacing: 6) {
                    Toggle("Create SFX archive", isOn: .constant(false))
                        .disabled(true)
                        .help("Self-extracting archives are Windows programs; the macOS 7-Zip engine cannot make them.")
                    Toggle("Compress shared files", isOn: $options.compressSharedFiles)
                        .help("Also compress files that another app has open for writing")
                    Toggle("Delete files after compression", isOn: $options.deleteAfterCompression)
                        .help("Deletes the original files once the archive has been created successfully")
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(4)
            }

            GroupBox("Encryption") {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Enter password:")
                    passwordField("Password", text: $options.password)
                    if !showPassword {
                        Text("Reenter password:")
                        passwordField("Password again", text: $options.confirmPassword)
                    }
                    Toggle("Show password", isOn: $showPassword)
                        .onChange(of: showPassword) { shown in
                            if shown { options.confirmPassword = options.password }
                        }
                    HStack {
                        Text("Encryption method:")
                        Picker("Encryption method", selection: $options.encryption) {
                            ForEach(encryptionChoices) { Text($0.rawValue).tag($0) }
                        }
                        .labelsHidden()
                        .disabled(!options.canChooseEncryptionMethod)
                    }
                    Toggle("Encrypt file names", isOn: $options.encryptFileNames)
                        .disabled(!options.canEncryptNames)
                    if !options.canEncrypt {
                        Text("\(options.format.title) archives cannot be encrypted.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                .disabled(!options.canEncrypt)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(4)
            }
        }
    }

    private var encryptionChoices: [ArchiveOptions.Encryption] {
        let choices = options.format.encryptionMethods
        return choices.isEmpty ? [.aes256] : choices
    }

    @ViewBuilder
    private func passwordField(_ placeholder: String, text: Binding<String>) -> some View {
        Group {
            if showPassword {
                TextField(placeholder, text: text)
            } else {
                SecureField(placeholder, text: text)
            }
        }
        .textFieldStyle(.roundedBorder)
        .onChange(of: text.wrappedValue) { _ in
            if showPassword { options.confirmPassword = options.password }
        }
    }

    // MARK: - Footer

    private var footer: some View {
        HStack(alignment: .center) {
            if let problem = currentProblems.first {
                Label(problem, systemImage: "exclamationmark.triangle.fill")
                    .font(.callout)
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            Button("Cancel") { onCancel() }
                .keyboardShortcut(.cancelAction)
            Button("Create") {
                if options.deleteAfterCompression { confirmingDelete = true } else { create() }
            }
            .keyboardShortcut(.defaultAction)
            .disabled(!currentProblems.isEmpty)
        }
    }

    private var currentProblems: [String] {
        var check = options
        if showPassword { check.confirmPassword = check.password }
        return check.problems(itemCount: items.count)
    }

    // MARK: - Actions

    private func create() {
        var final = options
        if showPassword { final.confirmPassword = final.password }
        guard final.problems(itemCount: items.count).isEmpty else { return }
        onCreate(final)
    }

    private func browse() {
        let current = options.outputURL(defaultFolder: items.first?.deletingLastPathComponent()
            ?? FileManager.default.homeDirectoryForCurrentUser)
        Task { @MainActor in
            if let chosen = await MacDialogs.chooseArchiveLocation(current: current) {
                options.archivePath = chosen.path
                replaceExtension(with: options.format.fileExtension)
            }
        }
    }

    /// Keeps the name's extension in step with the chosen format.
    private func replaceExtension(with newExtension: String) {
        let trimmed = options.archivePath.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return }
        let path = trimmed as NSString
        let known = Set(ArchiveOptions.Format.allCases.map(\.fileExtension))
        let base = known.contains(path.pathExtension.lowercased()) ? path.deletingPathExtension : trimmed
        options.archivePath = (base as NSString).appendingPathExtension(newExtension) ?? trimmed
    }

    // MARK: - Layout helper

    private func row<Content: View>(_ label: String, @ViewBuilder content: () -> Content) -> some View {
        GridRow {
            Text(label)
                .lineLimit(1)
                .fixedSize()
            content()
                .labelsHidden()
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
