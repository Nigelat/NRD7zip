import Foundation

/// Every setting of the "Add to Archive" window, and how each one maps to a
/// `7zz` command-line switch. Kept free of AppKit and SwiftUI so the mapping
/// can be unit-tested.
///
/// A value of `nil` (shown as "Auto" in the window) means "let 7-Zip choose",
/// and adds no switch at all.
struct ArchiveOptions: Equatable, Codable {
    // MARK: Format

    enum Format: String, CaseIterable, Codable, Identifiable {
        case sevenZip = "7z", zip, tar, wim, gzip, bzip2, xz

        var id: String { rawValue }
        var title: String { rawValue }

        /// The `-t` switch value.
        var typeSwitch: String { rawValue }

        var fileExtension: String {
            switch self {
            case .sevenZip: return "7z"
            case .zip: return "zip"
            case .tar: return "tar"
            case .wim: return "wim"
            case .gzip: return "gz"
            case .bzip2: return "bz2"
            case .xz: return "xz"
            }
        }

        /// gzip, bzip2 and xz compress one file only; they cannot hold folders
        /// or several files (use tar first for that).
        var isSingleFileOnly: Bool { [.gzip, .bzip2, .xz].contains(self) }

        /// tar and wim only store files; they do not compress.
        var compresses: Bool { ![.tar, .wim].contains(self) }

        var methods: [Method] {
            switch self {
            case .sevenZip: return [.lzma2, .lzma, .ppmd, .bzip2]
            case .zip: return [.deflate, .deflate64, .bzip2, .lzma, .ppmd]
            case .gzip: return [.deflate]
            case .bzip2: return [.bzip2]
            case .xz: return [.lzma2]
            case .tar, .wim: return []
            }
        }

        var encryptionMethods: [Encryption] {
            switch self {
            case .sevenZip: return [.aes256]
            case .zip: return [.zipCrypto, .aes256]
            default: return []
            }
        }

        var supportsEncryption: Bool { !encryptionMethods.isEmpty }
        var supportsEncryptedNames: Bool { self == .sevenZip }
        var supportsSolid: Bool { self == .sevenZip }
        var supportsUpdateModes: Bool { !isSingleFileOnly }
        /// Multi-threading switch (-mmt) is understood by these formats.
        var supportsThreads: Bool { [.sevenZip, .zip, .bzip2, .xz].contains(self) }
    }

    // MARK: Method

    enum Method: String, CaseIterable, Codable, Identifiable {
        case lzma2 = "LZMA2", lzma = "LZMA", ppmd = "PPMd", bzip2 = "BZip2", deflate = "Deflate", deflate64 = "Deflate64"

        var id: String { rawValue }

        /// Dictionary (or, for PPMd, model memory) sizes offered, in bytes.
        var dictionarySizes: [Int64] {
            let kb: Int64 = 1 << 10, mb: Int64 = 1 << 20
            switch self {
            case .lzma, .lzma2:
                let megabytes: [Int64] = [1, 2, 3, 4, 6, 8, 12, 16, 24, 32, 48, 64, 96, 128, 192, 256, 384, 512, 768, 1024, 1536]
                return [64 * kb, 256 * kb] + megabytes.map { $0 * mb }
            case .ppmd:
                let megabytes: [Int64] = [1, 2, 3, 4, 6, 8, 12, 16, 24, 32, 48, 64, 96, 128, 192, 256, 384, 512, 768, 1024]
                return megabytes.map { $0 * mb }
            case .bzip2:
                let hundreds: [Int64] = [100, 200, 300, 400, 500, 600, 700, 800, 900]
                return hundreds.map { $0 * 1000 }
            case .deflate, .deflate64:
                return []
            }
        }

        /// Word sizes (fast bytes) offered; for PPMd this is the model order.
        var wordSizes: [Int] {
            switch self {
            case .lzma, .lzma2: return [8, 12, 16, 24, 32, 48, 64, 96, 128, 192, 256, 273]
            case .deflate: return [8, 12, 16, 24, 32, 48, 64, 96, 128, 192, 256, 258]
            case .deflate64: return [8, 12, 16, 24, 32, 48, 64, 96, 128, 192, 256, 257]
            case .ppmd: return [2, 3, 4, 5, 6, 7, 8, 10, 12, 14, 16, 20, 24, 28, 32]
            case .bzip2: return []
            }
        }

        var wordSizeTitle: String { self == .ppmd ? "Model order" : "Word size" }
        var dictionaryTitle: String { self == .ppmd ? "Model memory" : "Dictionary size" }
    }

    enum Encryption: String, CaseIterable, Codable, Identifiable {
        case aes256 = "AES-256", zipCrypto = "ZipCrypto"
        var id: String { rawValue }
    }

    // MARK: Update and path modes

    enum UpdateMode: String, CaseIterable, Codable, Identifiable {
        case addAndReplace = "Add and replace files"
        case updateAndAdd = "Update and add files"
        case freshen = "Freshen existing files"
        case synchronize = "Synchronize files"
        var id: String { rawValue }

        /// The -u switch, as in 7-Zip's documentation. Letters are file states
        /// (p: in archive but not among the items added, q: in archive but gone
        /// from disk, r: new on disk, x: archive copy newer, y: disk copy newer,
        /// z: same, w: cannot tell); digits are actions (0 drop, 1 keep the
        /// archive's copy, 2 compress the file from disk).
        var updateSwitch: String? {
            switch self {
            case .addAndReplace: return nil
            case .updateAndAdd: return "-up1q1r2x1y2z1w2"
            case .freshen: return "-up1q1r0x1y2z1w2"
            case .synchronize: return "-up0q0r2x1y2z1w2"
            }
        }
    }

    enum PathMode: String, CaseIterable, Codable, Identifiable {
        case relative = "Relative pathnames"
        case full = "Full pathnames"
        case absolute = "Absolute pathnames"
        var id: String { rawValue }

        var pathSwitch: String? {
            switch self {
            case .relative: return nil
            case .full: return "-spf2"
            case .absolute: return "-spf"
            }
        }
    }

    static let levels: [(value: Int, title: String)] = [
        (0, "0 - Store"), (1, "1 - Fastest"), (3, "3 - Fast"), (5, "5 - Normal"), (7, "7 - Maximum"), (9, "9 - Ultra"),
    ]

    /// Solid block sizes offered, in bytes. 0 means non-solid; -1 means one solid block.
    static let solidBlockSizes: [Int64] = {
        let megabytes: [Int64] = [1, 2, 4, 8, 16, 32, 64, 128, 256, 512]
        let gigabytes: [Int64] = [1, 2, 4, 8, 16, 32, 64]
        var sizes: [Int64] = [0]
        sizes.append(contentsOf: megabytes.map { $0 << 20 })
        sizes.append(contentsOf: gigabytes.map { $0 << 30 })
        sizes.append(-1)
        return sizes
    }()

    static let memoryPercents = [10, 20, 30, 40, 50, 60, 70, 75, 80, 90, 100]

    /// Common volume sizes for the "Split to volumes" box.
    static let volumePresets = ["10M", "100M", "650M - CD", "700M - CD", "1000M", "4092M - FAT", "4480M - DVD", "8128M - DVD DL", "23040M - BD"]

    // MARK: Settings

    var format: Format = .sevenZip
    var level: Int = 5
    var method: Method? = nil
    var dictionarySize: Int64? = nil
    var wordSize: Int? = nil
    var solidBlockSize: Int64? = nil
    var threads: Int? = nil
    var memoryPercent: Int? = nil
    var volumeSize: String = ""
    var parameters: String = ""
    var updateMode: UpdateMode = .addAndReplace
    var pathMode: PathMode = .relative
    var compressSharedFiles = false
    var deleteAfterCompression = false
    var encryption: Encryption = .aes256
    var encryptFileNames = false

    // Not saved between uses.
    var archivePath: String = ""
    var password: String = ""
    var confirmPassword: String = ""

    private enum CodingKeys: String, CodingKey {
        case format, level, method, dictionarySize, wordSize, solidBlockSize, threads, memoryPercent
        case volumeSize, parameters, updateMode, pathMode, compressSharedFiles, encryption, encryptFileNames
    }

    // MARK: What applies

    var effectiveMethod: Method? {
        guard format.compresses, level > 0 else { return nil }
        let methods = format.methods
        if let method, methods.contains(method) { return method }
        return methods.first
    }

    var canChooseLevel: Bool { format.compresses }
    var canChooseMethod: Bool { format.compresses && level > 0 && format.methods.count > 1 }
    var canChooseDictionary: Bool { !(effectiveMethod?.dictionarySizes.isEmpty ?? true) }
    var canChooseWordSize: Bool { !(effectiveMethod?.wordSizes.isEmpty ?? true) }
    var canChooseSolid: Bool { format.supportsSolid && level > 0 }
    var canChooseThreads: Bool { format.supportsThreads && level > 0 }
    var canChooseMemory: Bool { format.compresses && level > 0 }
    var canEncrypt: Bool { format.supportsEncryption }
    var canEncryptNames: Bool { format.supportsEncryptedNames }
    // As in Windows 7-Zip: enabled for every format that can be encrypted, even
    // before a password is typed (7z offers AES-256 only; zip also ZipCrypto).
    var canChooseEncryptionMethod: Bool { format.supportsEncryption }
    var canChooseUpdateMode: Bool { format.supportsUpdateModes }

    /// Creating a self-extracting archive needs 7-Zip's SFX module, a Windows
    /// program that the macOS engine does not include.
    static let sfxAvailable = false

    // MARK: Validation

    static func parseVolumeSize(_ text: String) -> String? {
        // Accept "100M", "100 MB", "700M - CD", "1g", "1048576".
        let first = text.split(separator: "-").first.map(String.init) ?? text
        let compact = first.replacingOccurrences(of: " ", with: "").lowercased()
        guard !compact.isEmpty else { return nil }
        var digits = ""
        var unit = ""
        for character in compact {
            if character.isNumber, unit.isEmpty { digits.append(character) } else { unit.append(character) }
        }
        guard let number = Int64(digits), number > 0 else { return nil }
        switch unit {
        case "", "b": return "\(number)b"
        case "k", "kb": return "\(number)k"
        case "m", "mb": return "\(number)m"
        case "g", "gb": return "\(number)g"
        default: return nil
        }
    }

    var passwordsMatch: Bool { password == confirmPassword }

    /// Problems that stop the archive from being created, in the order shown.
    func problems(itemCount: Int) -> [String] {
        var list: [String] = []
        if archivePath.trimmingCharacters(in: .whitespaces).isEmpty {
            list.append("Enter a name for the archive.")
        }
        if format.isSingleFileOnly && itemCount != 1 {
            list.append("\(format.title) can compress one file only. Choose 7z, zip or tar for several files or a folder.")
        }
        if !volumeSize.trimmingCharacters(in: .whitespaces).isEmpty && Self.parseVolumeSize(volumeSize) == nil {
            list.append("Volume size must be a number with an optional unit, for example 100M or 1G.")
        }
        if canEncrypt && !passwordsMatch {
            list.append("Passwords do not match.")
        }
        return list
    }

    // MARK: Output

    /// The archive file to create, with the format's extension added if missing.
    /// A bare name is placed in `defaultFolder`.
    func outputURL(defaultFolder: URL) -> URL {
        var path = (archivePath.trimmingCharacters(in: .whitespaces) as NSString).expandingTildeInPath
        if !path.hasPrefix("/") {
            path = defaultFolder.appendingPathComponent(path).path
        }
        var url = URL(fileURLWithPath: path)
        if url.pathExtension.lowercased() != format.fileExtension {
            url = url.appendingPathExtension(format.fileExtension)
        }
        return url
    }

    /// The file to open after creation: the first volume when splitting.
    func firstVolumeURL(for output: URL) -> URL {
        Self.parseVolumeSize(volumeSize) == nil ? output : URL(fileURLWithPath: output.path + ".001")
    }

    var usesPassword: Bool { canEncrypt && !password.isEmpty }

    /// The full `7zz` argument list, ending with "--" and the items.
    /// The password itself is never included: a bare `-p` makes 7-Zip read it
    /// from standard input.
    func arguments(output: URL, items: [URL]) -> [String] {
        var args = ["a", "-t\(format.typeSwitch)", "-bsp1", "-bb0", "-spd"]

        if canChooseLevel {
            args.append("-mx=\(level)")
        }

        if let method = effectiveMethod {
            args += methodArguments(method)
        }

        if canChooseSolid, let solid = solidBlockSize {
            switch solid {
            case 0: args.append("-ms=off")
            case -1: args.append("-ms=on")
            default: args.append("-ms=\(Self.sizeSwitch(solid))")
            }
        }
        if canChooseThreads, let threads {
            args.append("-mmt=\(threads)")
        }
        if canChooseMemory, let memoryPercent {
            args.append("-mmemuse=p\(memoryPercent)")
        }

        if usesPassword {
            args.append("-p")
            if format == .zip {
                args.append("-mem=\(encryption == .zipCrypto ? "ZipCrypto" : "AES256")")
            }
            if format.supportsEncryptedNames && encryptFileNames {
                args.append("-mhe=on")
            }
        }

        if let volume = Self.parseVolumeSize(volumeSize) {
            args.append("-v\(volume)")
        }
        if canChooseUpdateMode, let update = updateMode.updateSwitch {
            args.append(update)
        }
        if let path = pathMode.pathSwitch {
            args.append(path)
        }
        if compressSharedFiles {
            args.append("-ssw")
        }
        if deleteAfterCompression {
            args.append("-sdel")
        }

        // Free-form parameters, as in Windows 7-Zip: "x=9 mt=4" becomes -mx=9 -mmt=4.
        // A token that already starts with "-" is passed unchanged.
        for token in parameters.split(whereSeparator: \.isWhitespace).map(String.init) {
            args.append(token.hasPrefix("-") ? token : "-m\(token)")
        }

        args.append(output.path)
        args.append("--")
        args += items.map(\.path)
        return args
    }

    private func methodArguments(_ method: Method) -> [String] {
        let dictionary = dictionarySize.flatMap { method.dictionarySizes.contains($0) ? $0 : nil }
        let word = wordSize.flatMap { method.wordSizes.contains($0) ? $0 : nil }

        switch format {
        case .sevenZip:
            // One method string for the first coder: -m0=LZMA2:d=64m:fb=64
            var coder = method.rawValue
            if let dictionary {
                coder += method == .ppmd ? ":mem=\(Self.sizeSwitch(dictionary))" : ":d=\(Self.sizeSwitch(dictionary))"
            }
            if let word {
                coder += method == .ppmd ? ":o=\(word)" : ":fb=\(word)"
            }
            return ["-m0=\(coder)"]
        case .zip:
            var args = ["-mm=\(method.rawValue)"]
            if let dictionary {
                args.append(method == .ppmd ? "-mmem=\(Self.sizeSwitch(dictionary))" : "-md=\(Self.sizeSwitch(dictionary))")
            }
            if let word {
                args.append(method == .ppmd ? "-mo=\(word)" : "-mfb=\(word)")
            }
            return args
        case .gzip:
            return word.map { ["-mfb=\($0)"] } ?? []
        case .bzip2, .xz:
            return dictionary.map { ["-md=\(Self.sizeSwitch($0))"] } ?? []
        case .tar, .wim:
            return []
        }
    }

    /// 7-Zip size syntax: 64m, 2g, 256k, or plain bytes.
    static func sizeSwitch(_ bytes: Int64) -> String {
        if bytes >= 1 << 30, bytes % (1 << 30) == 0 { return "\(bytes >> 30)g" }
        if bytes >= 1 << 20, bytes % (1 << 20) == 0 { return "\(bytes >> 20)m" }
        if bytes >= 1 << 10, bytes % (1 << 10) == 0 { return "\(bytes >> 10)k" }
        return "\(bytes)b"
    }

    /// Human-readable size for the pickers: "64 MB", "900 KB".
    static func sizeTitle(_ bytes: Int64) -> String {
        if bytes >= 1 << 30, bytes % (1 << 30) == 0 { return "\(bytes >> 30) GB" }
        if bytes >= 1 << 20, bytes % (1 << 20) == 0 { return "\(bytes >> 20) MB" }
        if bytes >= 1 << 10, bytes % (1 << 10) == 0 { return "\(bytes >> 10) KB" }
        if bytes >= 1000, bytes % 1000 == 0 { return "\(bytes / 1000) KB" }
        return "\(bytes) bytes"
    }

    /// A sensible default archive name for these items: the item's own name for
    /// one item, otherwise the name of the folder they are in.
    static func defaultName(for items: [URL]) -> String {
        guard let first = items.first else { return "Archive" }
        if items.count == 1 {
            let isFolder = (try? first.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
            return isFolder ? first.lastPathComponent : first.deletingPathExtension().lastPathComponent
        }
        let parent = first.deletingLastPathComponent().lastPathComponent
        return parent.isEmpty || parent == "/" ? "Archive" : parent
    }

    // MARK: Remembering settings

    private static let defaultsKey = "AddToArchiveOptions"

    /// The settings used last time (never the password, name or delete option).
    static func saved() -> ArchiveOptions {
        guard let data = UserDefaults.standard.data(forKey: defaultsKey),
              let options = try? JSONDecoder().decode(ArchiveOptions.self, from: data)
        else { return ArchiveOptions() }
        return options
    }

    func save() {
        if let data = try? JSONEncoder().encode(self) {
            UserDefaults.standard.set(data, forKey: Self.defaultsKey)
        }
    }
}

extension ArchiveOptions {
    // Custom decoding so a missing or renamed key falls back to its default
    // instead of throwing away all saved settings.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init()
        format = (try? c.decode(Format.self, forKey: .format)) ?? format
        level = (try? c.decode(Int.self, forKey: .level)) ?? level
        method = try? c.decodeIfPresent(Method.self, forKey: .method)
        dictionarySize = try? c.decodeIfPresent(Int64.self, forKey: .dictionarySize)
        wordSize = try? c.decodeIfPresent(Int.self, forKey: .wordSize)
        solidBlockSize = try? c.decodeIfPresent(Int64.self, forKey: .solidBlockSize)
        threads = try? c.decodeIfPresent(Int.self, forKey: .threads)
        memoryPercent = try? c.decodeIfPresent(Int.self, forKey: .memoryPercent)
        volumeSize = (try? c.decode(String.self, forKey: .volumeSize)) ?? ""
        parameters = (try? c.decode(String.self, forKey: .parameters)) ?? ""
        updateMode = (try? c.decode(UpdateMode.self, forKey: .updateMode)) ?? updateMode
        pathMode = (try? c.decode(PathMode.self, forKey: .pathMode)) ?? pathMode
        compressSharedFiles = (try? c.decode(Bool.self, forKey: .compressSharedFiles)) ?? false
        encryption = (try? c.decode(Encryption.self, forKey: .encryption)) ?? encryption
        encryptFileNames = (try? c.decode(Bool.self, forKey: .encryptFileNames)) ?? false
    }
}
