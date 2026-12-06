import XCTest
@testable import NRD7zipApp

final class ArchiveListingTests: XCTestCase {
    func testParsesTechnicalListing() {
        let output = """

        7-Zip (z) 26.06 (arm64) : Copyright (c) 1999-2026 Igor Pavlov

        Listing archive: enc.7z

        --
        Path = enc.7z
        Type = 7z
        Physical Size = 302

        ----------
        Path = dir A
        Size = 0
        Packed Size = 0
        Modified = 2026-12-06 16:18:52.1090531
        Attributes = D drwxr-xr-x
        CRC =
        Encrypted = -
        Method =
        Block =

        Path = dir A/b.txt
        Size = 6
        Packed Size =
        Modified = 2026-12-06 16:18:52.1090531
        Attributes = A -rw-r--r--
        CRC = 279EB882
        Encrypted = +
        Method = LZMA2:12 7zAES:19
        Block = 0

        """
        let entries = ArchiveListing.parse(output)
        XCTAssertEqual(entries.map(\.path), ["dir A", "dir A/b.txt"])
        XCTAssertTrue(entries[0].isFolder)
        XCTAssertFalse(entries[0].isEncrypted)
        XCTAssertFalse(entries[1].isFolder)
        XCTAssertTrue(entries[1].isEncrypted)
        XCTAssertEqual(entries[1].size, 6)
        XCTAssertEqual(entries[1].modified, "2026-12-06 16:18")
        XCTAssertEqual(entries[1].name, "b.txt")
    }

    func testClassifiesPasswordFailures() {
        typealias E = SevenZipEngine.EngineError
        XCTAssertEqual(
            SevenZipEngine.classifyFailure(status: 255, output: "Enter password:\n\nBreak signaled", passwordSupplied: false),
            E.passwordRequired
        )
        XCTAssertEqual(
            SevenZipEngine.classifyFailure(status: 2, output: "ERROR: a.7z : Cannot open encrypted archive. Wrong password?", passwordSupplied: true),
            E.wrongPassword
        )
        XCTAssertEqual(
            SevenZipEngine.classifyFailure(status: 2, output: "ERROR: Data Error in encrypted file. Wrong password? : a.txt", passwordSupplied: true),
            E.wrongPassword
        )
        XCTAssertNil(SevenZipEngine.classifyFailure(status: 0, output: "Everything is Ok", passwordSupplied: true))
        XCTAssertEqual(
            SevenZipEngine.classifyFailure(status: 2, output: "ERROR: x.7z\nIs not archive", passwordSupplied: false),
            E.failed(status: 2, output: "ERROR: x.7z\nIs not archive")
        )
    }
}

/// Runs the real engine. Skipped until ./scripts/build-7zip-macos.sh has been run.
final class EncryptedArchiveIntegrationTests: XCTestCase {
    private var workDir: URL!

    override func setUpWithError() throws {
        try XCTSkipIf(SevenZipEngine.executableURL() == nil, "Build the engine first: ./scripts/build-7zip-macos.sh")
        workDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("nrd7zip-tests-\(UUID().uuidString)")
        let source = workDir.appendingPathComponent("source/dir A/sub")
        try FileManager.default.createDirectory(at: source, withIntermediateDirectories: true)
        try "hello".write(to: workDir.appendingPathComponent("source/a.txt"), atomically: true, encoding: .utf8)
        try "world".write(to: workDir.appendingPathComponent("source/dir A/b.txt"), atomically: true, encoding: .utf8)
        try "deep".write(to: source.appendingPathComponent("c.txt"), atomically: true, encoding: .utf8)
        try "dash".write(to: workDir.appendingPathComponent("source/-odd*.txt"), atomically: true, encoding: .utf8)
    }

    override func tearDownWithError() throws {
        if let workDir { try? FileManager.default.removeItem(at: workDir) }
    }

    private func makeArchive(encryptNames: Bool) async throws -> URL {
        let archive = workDir.appendingPathComponent(encryptNames ? "hdr.7z" : "enc.7z")
        let source = workDir.appendingPathComponent("source")
        var arguments = ["a", "-t7z", "-bsp0", "-spd", "-p"]
        if encryptNames { arguments.append("-mhe=on") }
        arguments += [archive.path, "--"] + ["a.txt", "dir A", "-odd*.txt"].map { source.appendingPathComponent($0).path }
        _ = try await SevenZipEngine.run(arguments, password: "s3cret\ns3cret")
        return archive
    }

    func testHeaderEncryptedArchiveNeedsPasswordAndRejectsWrongOne() async throws {
        let archive = try await makeArchive(encryptNames: true)

        do {
            _ = try await SevenZipEngine.run(["l", "-slt", archive.path])
            XCTFail("Listing without a password should fail")
        } catch let error as SevenZipEngine.EngineError {
            XCTAssertEqual(error, .passwordRequired)
        }

        do {
            _ = try await SevenZipEngine.run(["l", "-slt", archive.path], password: "nope")
            XCTFail("Listing with a wrong password should fail")
        } catch let error as SevenZipEngine.EngineError {
            XCTAssertEqual(error, .wrongPassword)
        }

        let output = try await SevenZipEngine.run(["l", "-slt", archive.path], password: "s3cret")
        let paths = Set(ArchiveListing.parse(output).map(\.path))
        XCTAssertTrue(paths.isSuperset(of: ["a.txt", "dir A", "dir A/b.txt", "dir A/sub/c.txt", "-odd*.txt"]))
    }

    func testExtractsSelectedItemsWithPassword() async throws {
        let archive = try await makeArchive(encryptNames: false)

        // File contents are encrypted but names are not: listing works without a password.
        let listing = try await SevenZipEngine.run(["l", "-slt", archive.path])
        XCTAssertTrue(ArchiveListing.parse(listing).contains(where: \.isEncrypted))

        let destination = workDir.appendingPathComponent("out")
        let arguments = ["x", "-y", "-bsp0", "-spd", "-o\(destination.path)", archive.path, "--", "dir A", "-odd*.txt"]

        do {
            _ = try await SevenZipEngine.run(arguments)
            XCTFail("Extracting without a password should fail")
        } catch let error as SevenZipEngine.EngineError {
            XCTAssertEqual(error, .passwordRequired)
        }
        do {
            _ = try await SevenZipEngine.run(arguments, password: "nope")
            XCTFail("Extracting with a wrong password should fail")
        } catch let error as SevenZipEngine.EngineError {
            XCTAssertEqual(error, .wrongPassword)
        }

        _ = try await SevenZipEngine.run(arguments, password: "s3cret")
        let fm = FileManager.default
        XCTAssertEqual(try String(contentsOf: destination.appendingPathComponent("dir A/sub/c.txt"), encoding: .utf8), "deep")
        XCTAssertTrue(fm.fileExists(atPath: destination.appendingPathComponent("-odd*.txt").path))
        XCTAssertFalse(fm.fileExists(atPath: destination.appendingPathComponent("a.txt").path), "Unselected item was extracted")
    }

    func testCancellingStopsTheEngine() async throws {
        let archive = try await makeArchive(encryptNames: false)
        let task = Task {
            try await SevenZipEngine.run(["t", "-bsp0", archive.path], password: "s3cret")
        }
        task.cancel()
        do {
            _ = try await task.value
        } catch let error as SevenZipEngine.EngineError {
            XCTAssertEqual(error, .cancelled)
        } catch is CancellationError {
            // Cancelled before 7-Zip started: also fine.
        }
    }
}
