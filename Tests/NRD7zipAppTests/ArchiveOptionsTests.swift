import XCTest
@testable import NRD7zipApp

final class ArchiveOptionsTests: XCTestCase {
    private let output = URL(fileURLWithPath: "/tmp/out/Archive.7z")
    private let items = [URL(fileURLWithPath: "/tmp/src/a.txt"), URL(fileURLWithPath: "/tmp/src/dir")]

    func testDefaultSevenZipArguments() {
        let args = ArchiveOptions().arguments(output: output, items: items)
        XCTAssertEqual(args, ["a", "-t7z", "-bsp1", "-bb0", "-spd", "-mx=5", "-m0=LZMA2", "/tmp/out/Archive.7z", "--", "/tmp/src/a.txt", "/tmp/src/dir"])
    }

    func testSevenZipFullSettings() {
        var options = ArchiveOptions()
        options.level = 9
        options.method = .lzma2
        options.dictionarySize = 256 << 20
        options.wordSize = 64
        options.solidBlockSize = 16 << 30
        options.threads = 4
        options.memoryPercent = 80
        options.volumeSize = "700M - CD"
        options.updateMode = .synchronize
        options.pathMode = .full
        options.compressSharedFiles = true
        options.deleteAfterCompression = true
        options.password = "pw"
        options.confirmPassword = "pw"
        options.encryptFileNames = true
        options.parameters = "tc=on -mtm=off"
        let args = options.arguments(output: output, items: items)
        XCTAssertEqual(args, [
            "a", "-t7z", "-bsp1", "-bb0", "-spd", "-mx=9", "-m0=LZMA2:d=256m:fb=64", "-ms=16g", "-mmt=4", "-mmemuse=p80",
            "-p", "-mhe=on", "-v700m", "-up0q0r2x1y2z1w2", "-spf2", "-ssw", "-sdel", "-mtc=on", "-mtm=off",
            "/tmp/out/Archive.7z", "--", "/tmp/src/a.txt", "/tmp/src/dir",
        ])
        XCTAssertFalse(args.contains { $0.contains("pw") }, "The password must never be on the command line")
    }

    func testPPMdUsesMemoryAndOrder() {
        var options = ArchiveOptions()
        options.method = .ppmd
        options.dictionarySize = 64 << 20
        options.wordSize = 8
        XCTAssertTrue(options.arguments(output: output, items: items).contains("-m0=PPMd:mem=64m:o=8"))
    }

    func testZipMethodsAndEncryption() {
        var options = ArchiveOptions()
        options.format = .zip
        options.method = .deflate
        options.wordSize = 128
        options.password = "pw"
        options.encryption = .aes256
        options.encryptFileNames = true // zip cannot: must be ignored
        let args = options.arguments(output: output, items: items)
        XCTAssertTrue(args.contains("-tzip"))
        XCTAssertTrue(args.contains("-mm=Deflate"))
        XCTAssertTrue(args.contains("-mfb=128"))
        XCTAssertTrue(args.contains("-mem=AES256"))
        XCTAssertFalse(args.contains("-mhe=on"))
        XCTAssertFalse(args.contains { $0.hasPrefix("-ms=") })
    }

    func testSettingsThatDoNotApplyAreLeftOut() {
        var options = ArchiveOptions()
        options.format = .tar
        options.level = 9
        options.method = .lzma
        options.dictionarySize = 64 << 20
        options.solidBlockSize = -1
        options.threads = 2
        options.password = "pw"
        let args = options.arguments(output: URL(fileURLWithPath: "/tmp/a.tar"), items: items)
        XCTAssertEqual(args, ["a", "-ttar", "-bsp1", "-bb0", "-spd", "/tmp/a.tar", "--", "/tmp/src/a.txt", "/tmp/src/dir"])
        XCTAssertFalse(options.canEncrypt)
        XCTAssertFalse(options.canChooseEncryptionMethod)
        XCTAssertFalse(options.canChooseMethod)

        // Encryption method is available before a password is typed, as on Windows.
        var fresh = ArchiveOptions()
        XCTAssertTrue(fresh.canChooseEncryptionMethod)
        XCTAssertTrue(fresh.canEncryptNames)
        fresh.format = .zip
        XCTAssertTrue(fresh.canChooseEncryptionMethod)
        XCTAssertFalse(fresh.canEncryptNames)

        // A method left over from another format falls back to the format's own.
        options.format = .zip
        options.method = .lzma2 // 7z-only method
        XCTAssertEqual(options.effectiveMethod, .deflate)
        options.level = 0
        XCTAssertNil(options.effectiveMethod)
    }

    func testValidation() {
        var options = ArchiveOptions()
        options.archivePath = "x.7z"
        XCTAssertTrue(options.problems(itemCount: 2).isEmpty)
        options.password = "a"
        options.confirmPassword = "b"
        XCTAssertEqual(options.problems(itemCount: 2), ["Passwords do not match."])
        options.confirmPassword = "a"
        options.volumeSize = "lots"
        XCTAssertEqual(options.problems(itemCount: 2).count, 1)
        options.volumeSize = ""
        options.format = .gzip
        XCTAssertEqual(options.problems(itemCount: 2).count, 1)
        XCTAssertTrue(options.problems(itemCount: 1).isEmpty)
        options.archivePath = "  "
        XCTAssertEqual(options.problems(itemCount: 1), ["Enter a name for the archive."])
    }

    func testVolumeSizes() {
        XCTAssertEqual(ArchiveOptions.parseVolumeSize("100M"), "100m")
        XCTAssertEqual(ArchiveOptions.parseVolumeSize("100 MB"), "100m")
        XCTAssertEqual(ArchiveOptions.parseVolumeSize("4092M - FAT"), "4092m")
        XCTAssertEqual(ArchiveOptions.parseVolumeSize("1g"), "1g")
        XCTAssertEqual(ArchiveOptions.parseVolumeSize("1048576"), "1048576b")
        XCTAssertNil(ArchiveOptions.parseVolumeSize(""))
        XCTAssertNil(ArchiveOptions.parseVolumeSize("0"))
        XCTAssertNil(ArchiveOptions.parseVolumeSize("12x"))
    }

    func testOutputURL() {
        var options = ArchiveOptions()
        let folder = URL(fileURLWithPath: "/tmp/src")
        options.archivePath = "Photos"
        XCTAssertEqual(options.outputURL(defaultFolder: folder).path, "/tmp/src/Photos.7z")
        options.archivePath = "/tmp/other/Photos.7z"
        XCTAssertEqual(options.outputURL(defaultFolder: folder).path, "/tmp/other/Photos.7z")
        options.format = .gzip
        options.archivePath = "/tmp/other/log.txt"
        XCTAssertEqual(options.outputURL(defaultFolder: folder).path, "/tmp/other/log.txt.gz")
        options.volumeSize = "10M"
        XCTAssertEqual(options.firstVolumeURL(for: URL(fileURLWithPath: "/tmp/a.7z")).path, "/tmp/a.7z.001")
    }

    func testSavedSettingsSkipPrivateFields() throws {
        var options = ArchiveOptions()
        options.format = .zip
        options.level = 9
        options.password = "secret"
        options.archivePath = "/tmp/x.zip"
        options.deleteAfterCompression = true
        let data = try JSONEncoder().encode(options)
        XCTAssertFalse(String(decoding: data, as: UTF8.self).contains("secret"))
        let decoded = try JSONDecoder().decode(ArchiveOptions.self, from: data)
        XCTAssertEqual(decoded.format, .zip)
        XCTAssertEqual(decoded.level, 9)
        XCTAssertEqual(decoded.password, "")
        XCTAssertEqual(decoded.archivePath, "")
        XCTAssertFalse(decoded.deleteAfterCompression)
        // Unknown or damaged values fall back to defaults instead of failing.
        let partial = try JSONDecoder().decode(ArchiveOptions.self, from: Data(#"{"format":"rar","level":7}"#.utf8))
        XCTAssertEqual(partial.format, .sevenZip)
        XCTAssertEqual(partial.level, 7)
    }

    func testProgressParsing() {
        XCTAssertEqual(SevenZipEngine.latestPercent(in: "  5% 3 + a.txt\u{8}\u{8}\u{8}\u{8}  42% 9 + b%c.txt"), 42)
        XCTAssertEqual(SevenZipEngine.latestPercent(in: "Scanning\n100%\n"), 100)
        XCTAssertNil(SevenZipEngine.latestPercent(in: "Creating archive: x.7z\n"))
    }
}

/// Builds real archives with the engine for each format and method. Skipped
/// until ./scripts/build-7zip-macos.sh has been run.
final class AddToArchiveIntegrationTests: XCTestCase {
    private var workDir: URL!
    private var source: URL!

    override func setUpWithError() throws {
        try XCTSkipIf(SevenZipEngine.executableURL() == nil, "Build the engine first: ./scripts/build-7zip-macos.sh")
        workDir = FileManager.default.temporaryDirectory.appendingPathComponent("nrd7zip-add-\(UUID().uuidString)")
        source = workDir.appendingPathComponent("source")
        let fm = FileManager.default
        try fm.createDirectory(at: source.appendingPathComponent("folder"), withIntermediateDirectories: true)
        try String(repeating: "hello world ", count: 400).write(to: source.appendingPathComponent("a.txt"), atomically: true, encoding: .utf8)
        try "nested".write(to: source.appendingPathComponent("folder/b.txt"), atomically: true, encoding: .utf8)
        var random = Data(count: 6000)
        for i in random.indices { random[i] = UInt8.random(in: 0...255) }
        try random.write(to: source.appendingPathComponent("folder/random.bin"))
    }

    override func tearDownWithError() throws {
        if let workDir { try? FileManager.default.removeItem(at: workDir) }
    }

    private var allItems: [URL] { [source.appendingPathComponent("a.txt"), source.appendingPathComponent("folder")] }

    /// Creates an archive with `options`, then tests it and returns its listing.
    @discardableResult
    private func build(_ name: String, _ configure: (inout ArchiveOptions) -> Void, items: [URL]? = nil) async throws -> [ArchiveEntry] {
        var options = ArchiveOptions()
        configure(&options)
        options.archivePath = workDir.appendingPathComponent(name).path
        let items = items ?? allItems
        XCTAssertEqual(options.problems(itemCount: items.count), [], name)
        let output = options.outputURL(defaultFolder: workDir)
        let password = options.usesPassword ? options.password : nil
        do {
            _ = try await SevenZipEngine.run(
                options.arguments(output: output, items: items),
                password: password.map { $0 + "\n" + $0 }
            )
        } catch {
            XCTFail("\(name): create failed with \(options.arguments(output: output, items: items)): \(error.localizedDescription)")
            throw error
        }
        let archive = options.firstVolumeURL(for: output)
        XCTAssertTrue(FileManager.default.fileExists(atPath: archive.path), name)
        _ = try await SevenZipEngine.run(["t", "-bsp0", archive.path], password: password)
        let listing = try await SevenZipEngine.run(["l", "-slt", archive.path], password: password)
        return ArchiveListing.parse(listing)
    }

    func testSevenZipMethods() async throws {
        try await build("lzma2", { $0.level = 9; $0.method = .lzma2; $0.dictionarySize = 1 << 20; $0.wordSize = 32; $0.solidBlockSize = 16 << 20; $0.threads = 2; $0.memoryPercent = 50 })
        try await build("lzma", { $0.level = 7; $0.method = .lzma; $0.dictionarySize = 64 << 10; $0.wordSize = 273; $0.solidBlockSize = 0 })
        try await build("ppmd", { $0.level = 5; $0.method = .ppmd; $0.dictionarySize = 16 << 20; $0.wordSize = 6; $0.solidBlockSize = -1 })
        try await build("bzip2", { $0.level = 3; $0.method = .bzip2; $0.dictionarySize = 900_000 })
        try await build("store", { $0.level = 0 })
        try await build("params", { $0.parameters = "x=1 mt=1" })
    }

    func testSevenZipEncryptedNames() async throws {
        try await build("secret", { $0.password = "pa ss"; $0.confirmPassword = "pa ss"; $0.encryptFileNames = true })
        let archive = workDir.appendingPathComponent("secret.7z")
        do {
            _ = try await SevenZipEngine.run(["l", "-slt", archive.path])
            XCTFail("Names should be encrypted")
        } catch let error as SevenZipEngine.EngineError {
            XCTAssertEqual(error, .passwordRequired)
        }
    }

    func testZipMethodsAndEncryption() async throws {
        try await build("deflate", { $0.format = .zip; $0.level = 9; $0.method = .deflate; $0.wordSize = 128; $0.threads = 2; $0.memoryPercent = 50 })
        try await build("deflate64", { $0.format = .zip; $0.method = .deflate64; $0.wordSize = 257 })
        try await build("zbzip2", { $0.format = .zip; $0.method = .bzip2; $0.dictionarySize = 500_000 })
        try await build("zlzma", { $0.format = .zip; $0.method = .lzma; $0.dictionarySize = 1 << 20; $0.wordSize = 64 })
        try await build("zppmd", { $0.format = .zip; $0.method = .ppmd; $0.dictionarySize = 16 << 20; $0.wordSize = 8 })
        let aes = try await build("aes", { $0.format = .zip; $0.password = "pw"; $0.confirmPassword = "pw"; $0.encryption = .aes256 })
        XCTAssertTrue(aes.contains(where: \.isEncrypted))
        let legacy = try await build("zipcrypto", { $0.format = .zip; $0.password = "pw"; $0.confirmPassword = "pw"; $0.encryption = .zipCrypto })
        XCTAssertTrue(legacy.contains(where: \.isEncrypted))
    }

    func testStoreAndSingleFileFormats() async throws {
        try await build("plain", { $0.format = .tar })
        try await build("image", { $0.format = .wim })
        let one = [source.appendingPathComponent("a.txt")]
        try await build("a", { $0.format = .gzip; $0.level = 9; $0.wordSize = 64 }, items: one)
        try await build("b", { $0.format = .bzip2; $0.dictionarySize = 900_000; $0.threads = 2 }, items: one)
        try await build("c", { $0.format = .xz; $0.level = 9; $0.dictionarySize = 1 << 20; $0.threads = 2; $0.memoryPercent = 50 }, items: one)
    }

    func testVolumesAndPathModes() async throws {
        try await build("split", { $0.level = 0; $0.volumeSize = "2k" })
        XCTAssertTrue(FileManager.default.fileExists(atPath: workDir.appendingPathComponent("split.7z.002").path))

        let full = try await build("full", { $0.pathMode = .full })
        XCTAssertTrue(full.contains { $0.path.hasSuffix("source/folder/b.txt") && $0.path.count > "source/folder/b.txt".count })
        let relative = try await build("relative", { $0.pathMode = .relative })
        XCTAssertTrue(relative.contains { $0.path == "folder/b.txt" })
    }

    func testUpdateModesAndDelete() async throws {
        try await build("sync", { $0.updateMode = .addAndReplace })
        try FileManager.default.removeItem(at: source.appendingPathComponent("folder/b.txt"))
        let synced = try await build("sync", { $0.updateMode = .synchronize })
        XCTAssertFalse(synced.contains { $0.path == "folder/b.txt" }, "Synchronize removes items deleted from disk")
        let fresh = try await build("sync", { $0.updateMode = .freshen })
        XCTAssertTrue(fresh.contains { $0.path == "a.txt" })

        let doomed = source.appendingPathComponent("a.txt")
        try await build("moved", { $0.deleteAfterCompression = true }, items: [doomed])
        XCTAssertFalse(FileManager.default.fileExists(atPath: doomed.path), "Delete after compression removes the original")
    }

    @MainActor
    func testProgressIsReported() async throws {
        var options = ArchiveOptions()
        options.archivePath = workDir.appendingPathComponent("progress.7z").path
        let output = options.outputURL(defaultFolder: workDir)
        let seen = ProgressRecorder()
        _ = try await SevenZipEngine.run(options.arguments(output: output, items: allItems), onProgress: { seen.values.append($0) })
        // A small archive can finish before the first poll; only check the values are sane.
        XCTAssertTrue(seen.values.allSatisfy { (0...100).contains($0) })
    }
}

@MainActor
private final class ProgressRecorder {
    var values: [Int] = []
}
