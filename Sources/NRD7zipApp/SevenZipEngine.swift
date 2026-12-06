import Foundation

/// Runs the bundled `7zz` command-line engine.
///
/// Design rules that keep the UI from crashing or hanging:
/// * `7zz` never sees an interactive terminal. Its standard input is either
///   `/dev/null` or a pipe that already holds the password and is then closed,
///   so a password prompt can never block forever.
/// * The password is written to standard input instead of being passed as
///   `-p<password>`, so it does not show up in `ps` or Activity Monitor.
/// * Waiting is done with `terminationHandler` and a continuation, so no
///   Swift concurrency thread is blocked while 7-Zip works.
/// * Cancelling the calling task terminates the `7zz` process.
enum SevenZipEngine {
    enum EngineError: LocalizedError, Equatable {
        case missing
        case passwordRequired
        case wrongPassword
        case cancelled
        case failed(status: Int32, output: String)

        var errorDescription: String? {
            switch self {
            case .missing:
                return "The 7-Zip engine (7zz) was not found. In Terminal, open the NRD7zip folder and run: ./scripts/build-7zip-macos.sh"
            case .passwordRequired:
                return "This archive is password-protected. Enter its password to continue."
            case .wrongPassword:
                return "The password is incorrect."
            case .cancelled:
                return "The operation was cancelled."
            case let .failed(status, output):
                let details = SevenZipEngine.errorLines(in: output)
                return details.isEmpty
                    ? "7-Zip stopped with exit code \(status)."
                    : "7-Zip stopped with exit code \(status).\n\n\(details)"
            }
        }
    }

    static func executableURL() -> URL? {
        let fileManager = FileManager.default
        var candidates: [URL] = []

        if let configuredPath = ProcessInfo.processInfo.environment["NRD7ZIP_ENGINE"], !configuredPath.isEmpty {
            candidates.append(URL(fileURLWithPath: configuredPath))
        }
        if let resourceURL = Bundle.main.resourceURL {
            candidates.append(resourceURL.appendingPathComponent("7zz"))
        }
        // Development builds started with `swift run` from the project folder.
        candidates.append(URL(fileURLWithPath: fileManager.currentDirectoryPath)
            .appendingPathComponent("build/engine/7zz"))
        // Development builds started from Xcode, whose working directory is not
        // the project folder: locate the project from this source file's path.
        let projectRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent() // NRD7zipApp
            .deletingLastPathComponent() // Sources
            .deletingLastPathComponent() // project root
        candidates.append(projectRoot.appendingPathComponent("build/engine/7zz"))

        return candidates.first { fileManager.isExecutableFile(atPath: $0.path) }
    }

    /// Runs `7zz` with `arguments`. When `password` is non-nil it is supplied on
    /// standard input in answer to 7-Zip's own "Enter password" prompt.
    ///
    /// When `onProgress` is given, the output is watched while 7-Zip works and
    /// each new percentage (0...100) is reported on the main actor. The
    /// arguments must then include `-bsp1` so 7-Zip prints its progress.
    static func run(
        _ arguments: [String],
        password: String? = nil,
        onProgress: (@MainActor @Sendable (Int) -> Void)? = nil
    ) async throws -> String {
        guard let executable = executableURL() else {
            throw EngineError.missing
        }
        return try await run(executable: executable, arguments: arguments, password: password, onProgress: onProgress)
    }

    static func run(
        executable: URL,
        arguments: [String],
        password: String?,
        onProgress: (@MainActor @Sendable (Int) -> Void)? = nil
    ) async throws -> String {
        try Task.checkCancellation()

        let outputURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("nrd7zip-\(UUID().uuidString).log")
        guard FileManager.default.createFile(atPath: outputURL.path, contents: nil) else {
            throw CocoaError(.fileWriteUnknown)
        }
        defer { try? FileManager.default.removeItem(at: outputURL) }

        // Output goes to a file rather than a pipe so a large listing can never
        // fill a pipe buffer and deadlock the child process.
        let outputHandle = try FileHandle(forWritingTo: outputURL)
        defer { try? outputHandle.close() }

        let process = Process()
        process.executableURL = executable
        process.arguments = arguments
        process.standardOutput = outputHandle
        process.standardError = outputHandle

        // Apps started from Finder have no locale set. Force UTF-8 so file names
        // and passwords with non-ASCII characters round-trip correctly.
        var environment = ProcessInfo.processInfo.environment
        environment["LC_ALL"] = "en_US.UTF-8"
        environment["LANG"] = "en_US.UTF-8"
        process.environment = environment

        let inputPipe: Pipe?
        if password != nil {
            let pipe = Pipe()
            process.standardInput = pipe
            inputPipe = pipe
        } else {
            guard let nullInput = FileHandle(forReadingAtPath: "/dev/null") else {
                throw CocoaError(.fileReadUnknown)
            }
            process.standardInput = nullInput
            inputPipe = nil
        }

        // Queue the password before launch. It is far smaller than the pipe
        // buffer, so this cannot block, and writing before launch means the
        // write can never hit a pipe whose reader has already gone (SIGPIPE).
        if let inputPipe, let password, let data = (password + "\n").data(using: .utf8) {
            try inputPipe.fileHandleForWriting.write(contentsOf: data)
        }

        let box = ProcessBox(process)

        // Watch the end of the output file for 7-Zip's "NN%" progress lines.
        let watcher: Task<Void, Never>? = onProgress.map { report in
            Task.detached(priority: .utility) {
                var last = -1
                while !Task.isCancelled {
                    try? await Task.sleep(nanoseconds: 250_000_000)
                    if let percent = latestPercent(inFileAt: outputURL), percent != last {
                        last = percent
                        await report(percent)
                    }
                }
            }
        }
        defer { watcher?.cancel() }

        let status: Int32 = try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Int32, Error>) in
                process.terminationHandler = { finished in
                    continuation.resume(returning: finished.terminationStatus)
                }
                do {
                    try process.run()
                } catch {
                    process.terminationHandler = nil
                    try? inputPipe?.fileHandleForWriting.close()
                    continuation.resume(throwing: error)
                    return
                }
                // Closing our end means a second prompt sees end-of-file and
                // 7-Zip exits instead of waiting for input that never comes.
                try? inputPipe?.fileHandleForWriting.close()
                box.started()
            }
        } onCancel: {
            box.terminate()
        }

        try? outputHandle.synchronize()
        let data = (try? Data(contentsOf: outputURL)) ?? Data()
        let output = String(decoding: data, as: UTF8.self)

        if Task.isCancelled || box.wasTerminated {
            throw EngineError.cancelled
        }
        if let error = classifyFailure(status: status, output: output, passwordSupplied: password != nil) {
            throw error
        }
        return output
    }

    /// Maps a 7-Zip exit status and its output to an error, or nil on success.
    static func classifyFailure(status: Int32, output: String, passwordSupplied: Bool) -> EngineError? {
        let lowered = output.lowercased()
        if lowered.contains("wrong password") {
            return passwordSupplied ? .wrongPassword : .passwordRequired
        }
        guard status != 0 else { return nil }
        // Without a password, 7-Zip prompts "Enter password:", reads end-of-file
        // from /dev/null and stops with "Break signaled" (exit code 255).
        if !passwordSupplied,
           lowered.contains("enter password") || lowered.contains("cannot get password") {
            return .passwordRequired
        }
        return .failed(status: status, output: output)
    }

    /// Reads the last few hundred bytes of the output file and returns the most
    /// recent progress percentage, if any.
    static func latestPercent(inFileAt url: URL) -> Int? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        guard let size = try? handle.seekToEnd() else { return nil }
        let start = size > 512 ? size - 512 : 0
        guard (try? handle.seek(toOffset: start)) != nil,
              let data = try? handle.readToEnd() else { return nil }
        return latestPercent(in: String(decoding: data, as: UTF8.self))
    }

    /// 7-Zip redraws its progress line with backspaces, so the output looks like
    /// "  5% 3 + a.txt\b\b\b…  42% 9 + b.txt". Returns the last percentage.
    static func latestPercent(in text: String) -> Int? {
        let segments = text.split(whereSeparator: { $0 == "\u{8}" || $0.isNewline })
        for segment in segments.reversed() {
            let trimmed = segment.drop(while: { $0 == " " })
            guard let percentIndex = trimmed.firstIndex(of: "%") else { continue }
            let digits = trimmed[trimmed.startIndex..<percentIndex]
            if !digits.isEmpty, digits.count <= 3, digits.allSatisfy(\.isNumber), let value = Int(digits), value <= 100 {
                return value
            }
        }
        return nil
    }

    /// The lines of 7-Zip output worth showing to a person.
    static func errorLines(in output: String) -> String {
        let interesting = output
            .split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { line in
                let lowered = line.lowercased()
                return lowered.hasPrefix("error") || lowered.contains("warning")
                    || lowered.contains("is not archive") || lowered.contains("cannot")
            }
        let text = interesting.isEmpty
            ? output.trimmingCharacters(in: .whitespacesAndNewlines)
            : interesting.joined(separator: "\n")
        return String(text.suffix(2_000))
    }
}

/// Lets the cancellation handler terminate a process that may or may not have
/// started yet, from any thread.
private final class ProcessBox: @unchecked Sendable {
    private let lock = NSLock()
    private let process: Process
    private var isStarted = false
    private var cancelRequested = false
    private var terminated = false

    var wasTerminated: Bool {
        lock.lock()
        defer { lock.unlock() }
        return terminated
    }

    init(_ process: Process) { self.process = process }

    func started() {
        lock.lock()
        isStarted = true
        let shouldTerminate = cancelRequested
        lock.unlock()
        if shouldTerminate { terminate() }
    }

    func terminate() {
        lock.lock()
        cancelRequested = true
        let canTerminate = isStarted && process.isRunning
        if canTerminate { terminated = true }
        lock.unlock()
        if canTerminate { process.terminate() }
    }
}
