import Foundation

/// Windows 7-Zip File Manager's "Split file" and "Combine files": cuts any file
/// into name.001, name.002, … and joins such parts back together. Plain
/// Foundation, so it can be unit-tested.
enum FileSplitter {
    enum SplitError: LocalizedError, Equatable {
        case badSize(String)
        case exists(String)
        case notFirstPart(String)
        case cancelled

        var errorDescription: String? {
            switch self {
            case let .badSize(text):
                return "“\(text)” is not a part size. Use a number with K, M or G, for example 100M."
            case let .exists(path):
                return "“\(path)” already exists. Move or rename it, then try again."
            case let .notFirstPart(name):
                return "“\(name)” is not the first part of a split file. Choose the file whose name ends in .001."
            case .cancelled:
                return "The operation was cancelled."
            }
        }
    }

    /// Lets a running split or combine see that Stop was pressed.
    final class CancelFlag: @unchecked Sendable {
        private let lock = NSLock()
        private var cancelled = false

        func cancel() {
            lock.lock()
            cancelled = true
            lock.unlock()
        }

        func check() -> Bool {
            lock.lock()
            defer { lock.unlock() }
            return cancelled
        }
    }

    private static let bufferSize = 4 << 20

    /// "100M" → 104857600, as 7-Zip reads sizes (K, M and G are powers of 1024).
    /// Accepts "700M - CD" from the presets list.
    static func parseSize(_ text: String) -> Int64? {
        let first = text.split(separator: "-").first.map(String.init) ?? text
        let compact = first.replacingOccurrences(of: " ", with: "").lowercased()
        var digits = ""
        var unit = ""
        for character in compact {
            if character.isNumber, unit.isEmpty { digits.append(character) } else { unit.append(character) }
        }
        guard let number = Int64(digits), number > 0 else { return nil }
        let multiplier: Int64
        switch unit {
        case "", "b": multiplier = 1
        case "k", "kb": multiplier = 1 << 10
        case "m", "mb": multiplier = 1 << 20
        case "g", "gb": multiplier = 1 << 30
        default: return nil
        }
        let (bytes, overflow) = number.multipliedReportingOverflow(by: multiplier)
        return overflow ? nil : bytes
    }

    static func partURL(for file: URL, index: Int) -> URL {
        URL(fileURLWithPath: file.path + String(format: ".%03d", index))
    }

    /// Runs `work` off the main thread; cancelling the calling task sets the flag.
    static func runCancellable<T>(_ work: @escaping @Sendable (CancelFlag) throws -> T) async throws -> T {
        let flag = CancelFlag()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                DispatchQueue.global(qos: .userInitiated).async {
                    do {
                        continuation.resume(returning: try work(flag))
                    } catch SplitError.cancelled {
                        continuation.resume(throwing: CancellationError())
                    } catch {
                        continuation.resume(throwing: error)
                    }
                }
            }
        } onCancel: {
            flag.cancel()
        }
    }

    /// Splits `file` into parts of `volumeSize` bytes next to it. Never
    /// overwrites; on error or cancel the parts written so far are removed.
    @discardableResult
    static func split(
        _ file: URL,
        volumeSize: Int64,
        isCancelled: () -> Bool = { false },
        progress: (Double) -> Void = { _ in }
    ) throws -> [URL] {
        let fileManager = FileManager.default
        let total = (try fileManager.attributesOfItem(atPath: file.path)[.size] as? NSNumber)?.int64Value ?? 0
        let count = max(1, Int((total + volumeSize - 1) / volumeSize))
        let parts = (1...count).map { partURL(for: file, index: $0) }
        if let existing = parts.first(where: { fileManager.fileExists(atPath: $0.path) }) {
            throw SplitError.exists(existing.path)
        }

        let input = try FileHandle(forReadingFrom: file)
        defer { try? input.close() }
        var written: [URL] = []
        do {
            var done: Int64 = 0
            for part in parts {
                guard fileManager.createFile(atPath: part.path, contents: nil) else {
                    throw CocoaError(.fileWriteUnknown, userInfo: [NSFilePathErrorKey: part.path])
                }
                written.append(part)
                let output = try FileHandle(forWritingTo: part)
                defer { try? output.close() }
                var remaining = volumeSize
                while remaining > 0 {
                    if isCancelled() { throw SplitError.cancelled }
                    let chunk = try input.read(upToCount: Int(min(Int64(bufferSize), remaining))) ?? Data()
                    if chunk.isEmpty { break }
                    try output.write(contentsOf: chunk)
                    remaining -= Int64(chunk.count)
                    done += Int64(chunk.count)
                    if total > 0 { progress(Double(done) / Double(total)) }
                }
            }
            return written
        } catch {
            for part in written { try? fileManager.removeItem(at: part) }
            throw error
        }
    }

    /// Joins name.001, name.002, … into `name` next to them. Never overwrites;
    /// on error or cancel the partly written file is removed.
    @discardableResult
    static func combine(
        firstVolume: URL,
        isCancelled: () -> Bool = { false },
        progress: (Double) -> Void = { _ in }
    ) throws -> URL {
        let fileManager = FileManager.default
        guard firstVolume.pathExtension == "001" else {
            throw SplitError.notFirstPart(firstVolume.lastPathComponent)
        }
        let output = firstVolume.deletingPathExtension()
        if fileManager.fileExists(atPath: output.path) {
            throw SplitError.exists(output.path)
        }
        var parts: [URL] = []
        var index = 1
        while fileManager.fileExists(atPath: partURL(for: output, index: index).path) {
            parts.append(partURL(for: output, index: index))
            index += 1
        }
        let total = parts.reduce(Int64(0)) { sum, part in
            sum + ((try? fileManager.attributesOfItem(atPath: part.path)[.size] as? NSNumber)?.int64Value ?? 0)
        }

        guard fileManager.createFile(atPath: output.path, contents: nil) else {
            throw CocoaError(.fileWriteUnknown, userInfo: [NSFilePathErrorKey: output.path])
        }
        do {
            let handle = try FileHandle(forWritingTo: output)
            defer { try? handle.close() }
            var done: Int64 = 0
            for part in parts {
                let input = try FileHandle(forReadingFrom: part)
                defer { try? input.close() }
                while true {
                    if isCancelled() { throw SplitError.cancelled }
                    let chunk = try input.read(upToCount: bufferSize) ?? Data()
                    if chunk.isEmpty { break }
                    try handle.write(contentsOf: chunk)
                    done += Int64(chunk.count)
                    if total > 0 { progress(Double(done) / Double(total)) }
                }
            }
            return output
        } catch {
            try? fileManager.removeItem(at: output)
            throw error
        }
    }
}
