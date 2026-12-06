import Foundation

/// The settings of the Extract window, as in Windows 7-Zip's Extract dialog,
/// and the rules that turn them into `7zz` switches. Kept free of AppKit and
/// SwiftUI so it can be unit-tested.
struct ExtractOptions: Equatable, Codable {
    enum PathMode: String, CaseIterable, Codable, Identifiable {
        case full = "Full pathnames"
        case none = "No pathnames"
        var id: String { rawValue }

        /// `x` keeps the folders inside the archive; `e` puts every file in one folder.
        var command: String { self == .full ? "x" : "e" }
    }

    enum OverwriteMode: String, CaseIterable, Codable, Identifiable {
        case ask = "Ask before overwrite"
        case overwrite = "Overwrite without prompt"
        case skip = "Skip existing files"
        case renameExtracted = "Auto rename extracted files"
        case renameExisting = "Auto rename existing files"
        var id: String { rawValue }

        /// The -ao switch. "Ask" is answered before 7-Zip starts (see
        /// `ExtractPlanner.conflicts`), so it has no switch of its own.
        var switchValue: String? {
            switch self {
            case .ask: return nil
            case .overwrite: return "-aoa"
            case .skip: return "-aos"
            case .renameExtracted: return "-aou"
            case .renameExisting: return "-aot"
            }
        }
    }

    var pathMode: PathMode = .full
    var overwriteMode: OverwriteMode = .ask
    /// Windows 7-Zip's "Eliminate duplication of root folder": extracting
    /// "Photos.zip" that holds a "Photos" folder into "Photos/" gives
    /// Photos/a.jpg rather than Photos/Photos/a.jpg.
    var eliminateDuplicateRoot = true
    /// A Mac extra: extract the tar inside .tar.gz, .tgz, .tar.xz and similar
    /// in one step, instead of leaving a .tar behind.
    var extractInnerTar = true
    /// Select the extracted items in Finder when done.
    var showInFinder = true

    /// The switches for one extraction. `overwrite` must already be resolved
    /// (never `.ask`); `paths` limits extraction to those archive paths.
    func arguments(archive: URL, destination: URL, overwrite: OverwriteMode, paths: [String] = [], eliminateRoot: Bool) -> [String] {
        var args = [pathMode.command, "-y", "-bsp1", "-bb0", "-spd"]
        // An unresolved "ask" falls back to renaming, so nothing is ever replaced
        // without the person having said so.
        args.append(overwrite.switchValue ?? "-aou")
        if eliminateRoot && pathMode == .full {
            args.append("-spe")
        }
        args.append("-o\(destination.path)")
        args.append(archive.path)
        if !paths.isEmpty {
            // "--" stops switch parsing, and -spd above turns off wildcards.
            args.append("--")
            args.append(contentsOf: paths)
        }
        return args
    }

    // MARK: Remembering settings

    private static let defaultsKey = "ExtractOptions"

    static func saved() -> ExtractOptions {
        guard let data = UserDefaults.standard.data(forKey: defaultsKey),
              let options = try? JSONDecoder().decode(ExtractOptions.self, from: data)
        else { return ExtractOptions() }
        return options
    }

    func save() {
        if let data = try? JSONEncoder().encode(self) {
            UserDefaults.standard.set(data, forKey: Self.defaultsKey)
        }
    }

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init()
        pathMode = (try? c.decode(PathMode.self, forKey: .pathMode)) ?? pathMode
        overwriteMode = (try? c.decode(OverwriteMode.self, forKey: .overwriteMode)) ?? overwriteMode
        eliminateDuplicateRoot = (try? c.decode(Bool.self, forKey: .eliminateDuplicateRoot)) ?? eliminateDuplicateRoot
        extractInnerTar = (try? c.decode(Bool.self, forKey: .extractInnerTar)) ?? extractInnerTar
        showInFinder = (try? c.decode(Bool.self, forKey: .showInFinder)) ?? showInFinder
    }
}

/// File-name rules for extracting archives picked in Finder.
enum ExtractPlanner {
    /// Extensions of compressed tar files, longest first.
    static let tarSuffixes = [
        ".tar.gz", ".tar.bz2", ".tar.xz", ".tar.zst", ".tar.lz", ".tar.lzma", ".tar.z",
        ".tgz", ".tbz2", ".tbz", ".txz", ".tzst", ".tlz", ".taz",
    ]

    static func isCompressedTar(_ name: String) -> Bool {
        let lowered = name.lowercased()
        return tarSuffixes.contains { lowered.hasSuffix($0) }
    }

    /// The folder "Extract to <name>/" creates for an archive, as Windows 7-Zip
    /// names it, except that "photos.tar.gz" gives "photos" rather than
    /// "photos.tar".
    ///
    ///     Photos.zip          -> Photos
    ///     backup.7z.001       -> backup
    ///     movie.part1.rar     -> movie
    ///     site.tar.gz         -> site
    ///     README (no dot)     -> README-extracted
    static func folderName(for archive: URL) -> String {
        var name = archive.lastPathComponent
        var lowered = name.lowercased()

        // Split volumes: name.7z.001, name.zip.001
        if let range = lowered.range(of: #"\.\d{3}$"#, options: .regularExpression) {
            name = String(name[..<range.lowerBound])
            lowered = name.lowercased()
        }
        // RAR volumes: name.part1.rar, name.part01.rar
        if let range = lowered.range(of: #"\.part\d+\.rar$"#, options: .regularExpression) {
            return nonEmpty(String(name[..<range.lowerBound]), fallback: archive)
        }
        if let suffix = tarSuffixes.first(where: { lowered.hasSuffix($0) }) {
            return nonEmpty(String(name.dropLast(suffix.count)), fallback: archive)
        }
        guard let dot = name.lastIndex(of: "."), dot != name.startIndex else {
            return name + "-extracted"
        }
        return nonEmpty(String(name[..<dot]), fallback: archive)
    }

    private static func nonEmpty(_ name: String, fallback archive: URL) -> String {
        name.isEmpty ? archive.lastPathComponent + "-extracted" : name
    }

    /// True for the second and later parts of a split archive, which 7-Zip
    /// reads through the first part and must not be extracted on their own.
    static func isLaterVolume(_ url: URL) -> Bool {
        let lowered = url.lastPathComponent.lowercased()
        if let range = lowered.range(of: #"\.(\d{3})$"#, options: .regularExpression),
           let number = Int(lowered[range].dropFirst()) {
            return number > 1
        }
        if let range = lowered.range(of: #"\.part(\d+)\.rar$"#, options: .regularExpression) {
            let digits = lowered[range].filter(\.isNumber)
            return (Int(digits) ?? 1) > 1
        }
        // Old-style volumes: name.r00, name.z01 (the first part is .rar / .zip).
        return lowered.range(of: #"\.(r|z)\d{2}$"#, options: .regularExpression) != nil
    }

    /// The archives to work on from a Finder selection: folders and later
    /// volumes dropped, each first volume kept once, in the selection's order.
    static func archives(from urls: [URL], isFolder: (URL) -> Bool) -> [URL] {
        var seen = Set<String>()
        return urls.filter { url in
            guard !isFolder(url), !isLaterVolume(url) else { return false }
            return seen.insert(url.standardizedFileURL.path).inserted
        }
    }

    /// When the archive's items all sit in one root folder named like the
    /// destination folder, 7-Zip's -spe drops that level.
    static func rootIsDuplicated(entries: [ArchiveEntry], destination: URL) -> Bool {
        let root = destination.lastPathComponent
        guard !root.isEmpty, !entries.isEmpty else { return false }
        return entries.allSatisfy { entry in
            entry.path.split(separator: "/", maxSplits: 1, omittingEmptySubsequences: true).first.map(String.init) == root
        }
    }

    /// Files that extraction would write over, as paths relative to the
    /// destination. Used to answer "Ask before overwrite" once per archive.
    static func conflicts(
        entries: [ArchiveEntry],
        destination: URL,
        pathMode: ExtractOptions.PathMode,
        eliminateRoot: Bool,
        fileExists: (String) -> Bool
    ) -> [String] {
        let dropRoot = pathMode == .full && eliminateRoot && rootIsDuplicated(entries: entries, destination: destination)
        var result: [String] = []
        for entry in entries where !entry.isFolder {
            var relative: String
            switch pathMode {
            case .full:
                relative = entry.path
                if dropRoot, let slash = relative.firstIndex(of: "/") {
                    relative = String(relative[relative.index(after: slash)...])
                }
            case .none:
                relative = entry.name
            }
            guard !relative.isEmpty else { continue }
            if fileExists(destination.appendingPathComponent(relative).path) {
                result.append(relative)
            }
        }
        return result
    }
}
