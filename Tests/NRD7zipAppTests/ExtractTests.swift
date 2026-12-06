import XCTest
@testable import NRD7zipApp

final class ExtractPlannerTests: XCTestCase {
    private func name(_ file: String) -> String {
        ExtractPlanner.folderName(for: URL(fileURLWithPath: "/tmp/\(file)"))
    }

    func testFolderNamesMatchWindows7Zip() {
        XCTAssertEqual(name("Photos.zip"), "Photos")
        XCTAssertEqual(name("My Files.7z"), "My Files")
        XCTAssertEqual(name("backup.7z.001"), "backup")
        XCTAssertEqual(name("movie.part1.rar"), "movie")
        XCTAssertEqual(name("movie.part01.rar"), "movie")
        XCTAssertEqual(name("site.tar.gz"), "site")
        XCTAssertEqual(name("site.TGZ"), "site")
        XCTAssertEqual(name("notes.txt.gz"), "notes.txt")
        XCTAssertEqual(name("v1.2.3.zip"), "v1.2.3")
        XCTAssertEqual(name("README"), "README-extracted")
        XCTAssertEqual(name(".zip"), ".zip-extracted")
    }

    func testLaterVolumesAreSkipped() {
        let urls = ["a.7z.001", "a.7z.002", "b.part1.rar", "b.part2.rar", "c.zip", "c.z01", "d.rar", "d.r00", "e.zip"]
            .map { URL(fileURLWithPath: "/tmp/\($0)") }
        let kept = ExtractPlanner.archives(from: urls + [urls[4]], isFolder: { _ in false }).map(\.lastPathComponent)
        XCTAssertEqual(kept, ["a.7z.001", "b.part1.rar", "c.zip", "d.rar", "e.zip"])
        XCTAssertTrue(ExtractPlanner.archives(from: urls, isFolder: { _ in true }).isEmpty)
    }

    func testCompressedTarNames() {
        XCTAssertTrue(ExtractPlanner.isCompressedTar("x.tar.gz"))
        XCTAssertTrue(ExtractPlanner.isCompressedTar("x.txz"))
        XCTAssertFalse(ExtractPlanner.isCompressedTar("x.gz"))
        XCTAssertFalse(ExtractPlanner.isCompressedTar("x.tar"))
    }

    private func entry(_ path: String, folder: Bool = false) -> ArchiveEntry {
        ArchiveEntry(path: path, size: folder ? nil : 1, packedSize: nil, modified: "", isFolder: folder, isEncrypted: false)
    }

    func testRootDuplicationAndConflicts() {
        let entries = [entry("Photos", folder: true), entry("Photos/a.jpg"), entry("Photos/sub/b.jpg")]
        let destination = URL(fileURLWithPath: "/x/Photos")
        XCTAssertTrue(ExtractPlanner.rootIsDuplicated(entries: entries, destination: destination))
        XCTAssertFalse(ExtractPlanner.rootIsDuplicated(entries: entries, destination: URL(fileURLWithPath: "/x/Other")))
        XCTAssertFalse(ExtractPlanner.rootIsDuplicated(entries: entries + [entry("loose.txt")], destination: destination))

        let existing: Set<String> = ["/x/Photos/a.jpg", "/x/Photos/b.jpg"]
        XCTAssertEqual(
            ExtractPlanner.conflicts(entries: entries, destination: destination, pathMode: .full, eliminateRoot: true, fileExists: existing.contains),
            ["a.jpg"]
        )
        XCTAssertEqual(
            ExtractPlanner.conflicts(entries: entries, destination: destination, pathMode: .full, eliminateRoot: false, fileExists: existing.contains),
            []
        )
        XCTAssertEqual(
            ExtractPlanner.conflicts(entries: entries, destination: destination, pathMode: .none, eliminateRoot: false, fileExists: existing.contains),
            ["a.jpg", "b.jpg"]
        )
    }

    func testArgumentsForEachOverwriteMode() {
        var options = ExtractOptions()
        let archive = URL(fileURLWithPath: "/a/x.7z")
        let destination = URL(fileURLWithPath: "/a/x")
        XCTAssertEqual(
            options.arguments(archive: archive, destination: destination, overwrite: .skip, eliminateRoot: true),
            ["x", "-y", "-bsp1", "-bb0", "-spd", "-aos", "-spe", "-o/a/x", "/a/x.7z"]
        )
        XCTAssertTrue(options.arguments(archive: archive, destination: destination, overwrite: .ask, eliminateRoot: false).contains("-aou"))
        XCTAssertTrue(options.arguments(archive: archive, destination: destination, overwrite: .overwrite, eliminateRoot: false).contains("-aoa"))
        XCTAssertTrue(options.arguments(archive: archive, destination: destination, overwrite: .renameExisting, eliminateRoot: false).contains("-aot"))
        options.pathMode = .none
        let flat = options.arguments(archive: archive, destination: destination, overwrite: .skip, paths: ["-a b"], eliminateRoot: true)
        XCTAssertEqual(flat.first, "e")
        XCTAssertFalse(flat.contains("-spe"))
        XCTAssertEqual(Array(flat.suffix(2)), ["--", "-a b"])
    }

    func testSavedOptionsSurviveUnknownKeys() throws {
        let data = Data(#"{"overwriteMode":"Skip existing files","future":1}"#.utf8)
        let options = try JSONDecoder().decode(ExtractOptions.self, from: data)
        XCTAssertEqual(options.overwriteMode, .skip)
        XCTAssertEqual(options.pathMode, .full)
        XCTAssertTrue(options.eliminateDuplicateRoot)
    }

    func testArchiveProperties() {
        let output = "Listing archive: a.7z\n\n--\nPath = a.7z\nType = 7z\nPhysical Size = 302\nSolid = +\nComment = \n\n----------\nPath = b\n"
        let properties = ArchiveListing.properties(output)
        XCTAssertEqual(properties.map(\.key), ["Path", "Type", "Physical Size", "Solid"])
        XCTAssertEqual(properties[1].value, "7z")
    }

    func testChecksumOutputIsTrimmed() {
        let output = "\n7-Zip (z) 26.06 (x64) : Copyright\n 64-bit locale=C\n\nScanning\n1 file, 3 bytes (1 KiB)\n\nSHA256  Size  Name\nabc  3  x.txt\n\nEverything is Ok\n"
        XCTAssertEqual(ToolWindows.trimmedOutput(output), "SHA256  Size  Name\nabc  3  x.txt")
    }
}

final class FileSplitterTests: XCTestCase {
    private var workDir: URL!

    override func setUpWithError() throws {
        workDir = FileManager.default.temporaryDirectory.appendingPathComponent("nrd7zip-split-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: workDir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let workDir { try? FileManager.default.removeItem(at: workDir) }
    }

    func testParsesSizes() {
        XCTAssertEqual(FileSplitter.parseSize("100M"), 100 << 20)
        XCTAssertEqual(FileSplitter.parseSize("700M - CD"), 700 << 20)
        XCTAssertEqual(FileSplitter.parseSize("2 g"), 2 << 30)
        XCTAssertEqual(FileSplitter.parseSize("1000"), 1000)
        XCTAssertNil(FileSplitter.parseSize("abc"))
        XCTAssertNil(FileSplitter.parseSize("0M"))
        XCTAssertNil(FileSplitter.parseSize("5Q"))
    }

    func testSplitThenCombineRoundTrips() throws {
        let file = workDir.appendingPathComponent("data.bin")
        let bytes = Data((0..<10_000).map { UInt8($0 % 251) })
        try bytes.write(to: file)

        let parts = try FileSplitter.split(file, volumeSize: 3_000)
        XCTAssertEqual(parts.map(\.lastPathComponent), ["data.bin.001", "data.bin.002", "data.bin.003", "data.bin.004"])
        XCTAssertThrowsError(try FileSplitter.split(file, volumeSize: 3_000), "Must not overwrite parts")

        try FileManager.default.removeItem(at: file)
        let combined = try FileSplitter.combine(firstVolume: parts[0])
        XCTAssertEqual(combined, file)
        XCTAssertEqual(try Data(contentsOf: combined), bytes)
        XCTAssertThrowsError(try FileSplitter.combine(firstVolume: parts[0]), "Must not overwrite the output")
        XCTAssertThrowsError(try FileSplitter.combine(firstVolume: parts[1]), "Only the .001 part starts a combine")
    }

    func testCancelledSplitLeavesNothingBehind() throws {
        let file = workDir.appendingPathComponent("data.bin")
        try Data(count: 10_000).write(to: file)
        XCTAssertThrowsError(try FileSplitter.split(file, volumeSize: 3_000, isCancelled: { true }))
        let left = try FileManager.default.contentsOfDirectory(atPath: workDir.path)
        XCTAssertEqual(left, ["data.bin"])
    }
}

/// Runs the real engine with the Extract window's switches.
final class ExtractEngineTests: XCTestCase {
    private var workDir: URL!

    override func setUpWithError() throws {
        try XCTSkipIf(SevenZipEngine.executableURL() == nil, "Build the engine first: ./scripts/build-7zip-macos.sh")
        workDir = FileManager.default.temporaryDirectory.appendingPathComponent("nrd7zip-extract-\(UUID().uuidString)")
        let photos = workDir.appendingPathComponent("Photos/sub")
        try FileManager.default.createDirectory(at: photos, withIntermediateDirectories: true)
        try "a".write(to: workDir.appendingPathComponent("Photos/a.txt"), atomically: true, encoding: .utf8)
        try "b".write(to: photos.appendingPathComponent("b.txt"), atomically: true, encoding: .utf8)
    }

    override func tearDownWithError() throws {
        if let workDir { try? FileManager.default.removeItem(at: workDir) }
    }

    func testOwnFolderDropsDuplicatedRootAndHonoursOverwriteModes() async throws {
        let archive = workDir.appendingPathComponent("Photos.7z")
        _ = try await SevenZipEngine.run(["a", "-bsp0", "-spd", archive.path, "--", workDir.appendingPathComponent("Photos").path])
        let entries = ArchiveListing.parse(try await SevenZipEngine.run(["l", "-slt", archive.path]))

        let out = workDir.appendingPathComponent("out/\(ExtractPlanner.folderName(for: archive))")
        XCTAssertTrue(ExtractPlanner.rootIsDuplicated(entries: entries, destination: out))
        let options = ExtractOptions()
        _ = try await SevenZipEngine.run(options.arguments(archive: archive, destination: out, overwrite: .skip, eliminateRoot: true))
        XCTAssertEqual(try String(contentsOf: out.appendingPathComponent("a.txt"), encoding: .utf8), "a")
        XCTAssertTrue(FileManager.default.fileExists(atPath: out.appendingPathComponent("sub/b.txt").path))

        // Change a file, then check skip, rename and overwrite.
        try "changed".write(to: out.appendingPathComponent("a.txt"), atomically: true, encoding: .utf8)
        let clashes = ExtractPlanner.conflicts(
            entries: entries, destination: out, pathMode: .full, eliminateRoot: true,
            fileExists: { FileManager.default.fileExists(atPath: $0) }
        )
        XCTAssertEqual(Set(clashes), ["a.txt", "sub/b.txt"])

        _ = try await SevenZipEngine.run(options.arguments(archive: archive, destination: out, overwrite: .skip, eliminateRoot: true))
        XCTAssertEqual(try String(contentsOf: out.appendingPathComponent("a.txt"), encoding: .utf8), "changed")

        _ = try await SevenZipEngine.run(options.arguments(archive: archive, destination: out, overwrite: .renameExtracted, eliminateRoot: true))
        XCTAssertEqual(try String(contentsOf: out.appendingPathComponent("a.txt"), encoding: .utf8), "changed")
        XCTAssertEqual(try String(contentsOf: out.appendingPathComponent("a_1.txt"), encoding: .utf8), "a")

        _ = try await SevenZipEngine.run(options.arguments(archive: archive, destination: out, overwrite: .overwrite, eliminateRoot: true))
        XCTAssertEqual(try String(contentsOf: out.appendingPathComponent("a.txt"), encoding: .utf8), "a")
    }

    func testChecksumCommand() async throws {
        let file = workDir.appendingPathComponent("Photos/a.txt")
        let output = try await SevenZipEngine.run(["h", "-scrcSHA256", "-bsp0", "-spd", "--", file.path])
        // SHA-256 of "a"
        XCTAssertTrue(ToolWindows.trimmedOutput(output).contains("ca978112ca1bbdcafac231b39a23dc4da786eff8147c4e72b9807785afee48bb"))
    }
}
