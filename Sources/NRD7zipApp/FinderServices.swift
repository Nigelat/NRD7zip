import AppKit
import Foundation

/// Finder's right-click items, the macOS version of 7-Zip's Windows shell
/// menu. Each item is declared under NSServices in the app's Info.plist (see
/// scripts/make-app.sh); macOS calls the matching method below with the
/// selected files on a pasteboard. Services need no developer ID or Finder
/// extension, so they work in an ad-hoc signed build.
///
/// | Finder item                              | Windows 7-Zip item          |
/// |------------------------------------------|-----------------------------|
/// | Open Archive with NRD7zip                | Open archive                |
/// | Extract Files with NRD7zip…              | Extract files...            |
/// | Extract Here with NRD7zip                | Extract Here                |
/// | Extract to Own Folder with NRD7zip       | Extract to "Name\"          |
/// | Test Archive with NRD7zip                | Test archive                |
/// | Add to Archive with NRD7zip…             | Add to archive...           |
/// | Add to .7z with NRD7zip                  | Add to "Name.7z"            |
/// | Add to .zip with NRD7zip                 | Add to "Name.zip"           |
/// | Compress to .zip and Email with NRD7zip  | Compress to "Name.zip" and email |
/// | Calculate Checksums with NRD7zip         | CRC SHA >                   |
final class FinderServiceProvider: NSObject {
    // MARK: Archives

    @objc(openArchive:userData:error:)
    func openArchive(_ pasteboard: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString?>) {
        let archives = Self.archives(on: pasteboard)
        Task { @MainActor in
            guard let first = Self.require(archives) else { return }
            ArchiveModel.shared.openArchive(at: first)
        }
    }

    @objc(extractFiles:userData:error:)
    func extractFiles(_ pasteboard: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString?>) {
        let archives = Self.archives(on: pasteboard)
        Task { @MainActor in
            guard Self.require(archives) != nil else { return }
            ArchiveModel.shared.showExtractWindow(for: archives)
        }
    }

    @objc(extractHere:userData:error:)
    func extractHere(_ pasteboard: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString?>) {
        let archives = Self.archives(on: pasteboard)
        Task { @MainActor in
            guard Self.require(archives) != nil else { return }
            ArchiveModel.shared.extractArchives(archives, target: .here)
        }
    }

    @objc(extractToFolders:userData:error:)
    func extractToFolders(_ pasteboard: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString?>) {
        let archives = Self.archives(on: pasteboard)
        Task { @MainActor in
            guard Self.require(archives) != nil else { return }
            ArchiveModel.shared.extractArchives(archives, target: .ownFolders)
        }
    }

    @objc(testArchives:userData:error:)
    func testArchives(_ pasteboard: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString?>) {
        let archives = Self.archives(on: pasteboard)
        Task { @MainActor in
            guard Self.require(archives) != nil else { return }
            ArchiveModel.shared.testArchives(archives)
        }
    }

    // MARK: Any files and folders

    @objc(addToArchive:userData:error:)
    func addToArchive(_ pasteboard: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString?>) {
        let items = Self.items(on: pasteboard)
        Task { @MainActor in
            ArchiveModel.shared.addFromFinder(items)
        }
    }

    @objc(addTo7z:userData:error:)
    func addTo7z(_ pasteboard: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString?>) {
        let items = Self.items(on: pasteboard)
        Task { @MainActor in
            ArchiveModel.shared.quickAdd(items, format: .sevenZip)
        }
    }

    @objc(addToZip:userData:error:)
    func addToZip(_ pasteboard: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString?>) {
        let items = Self.items(on: pasteboard)
        Task { @MainActor in
            ArchiveModel.shared.quickAdd(items, format: .zip)
        }
    }

    @objc(compressAndEmail:userData:error:)
    func compressAndEmail(_ pasteboard: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString?>) {
        let items = Self.items(on: pasteboard)
        Task { @MainActor in
            ArchiveModel.shared.compressAndEmail(items)
        }
    }

    @objc(calculateChecksums:userData:error:)
    func calculateChecksums(_ pasteboard: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString?>) {
        let items = Self.items(on: pasteboard)
        Task { @MainActor in
            ToolWindows.showChecksums(for: items)
        }
    }

    // MARK: Reading the selection

    static func items(on pasteboard: NSPasteboard) -> [URL] {
        var urls = (pasteboard.readObjects(
            forClasses: [NSURL.self],
            options: [.urlReadingFileURLsOnly: true]
        ) as? [URL]) ?? []
        if urls.isEmpty,
           let paths = pasteboard.propertyList(forType: NSPasteboard.PasteboardType("NSFilenamesPboardType")) as? [String] {
            urls = paths.map { URL(fileURLWithPath: $0) }
        }
        let items = urls.map(\.standardizedFileURL)
        AppInfo.log("Finder service: \(items.count) item(s)")
        return items
    }

    /// The selected archives, without folders or the later parts of split archives.
    static func archives(on pasteboard: NSPasteboard) -> [URL] {
        ExtractPlanner.archives(from: items(on: pasteboard), isFolder: isFolder)
    }

    static func isFolder(_ url: URL) -> Bool {
        var isDirectory: ObjCBool = false
        return FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) && isDirectory.boolValue
    }

    @MainActor
    private static func require(_ archives: [URL]) -> URL? {
        guard let first = archives.first else {
            AppActivation.bringToFront()
            MacDialogs.showError("Select an archive. For an archive split into parts, select its first part (the one ending in .001 or .part1.rar).")
            return nil
        }
        return first
    }
}
