import AppKit
import SwiftUI

/// Small extra windows: checksums (Windows 7-Zip's "CRC SHA" menu) and the
/// benchmark (Tools > Benchmark). Each runs `7zz` on its own, so it never
/// blocks or is blocked by the main window.
@MainActor
enum ToolWindows {
    private static var open: [NSWindow] = []
    fileprivate static var delegates: [ObjectIdentifier: ToolWindowDelegate] = [:]

    static func showChecksums(for items: [URL]) {
        guard !items.isEmpty else { return }
        let model = ChecksumModel(items: items)
        let title = items.count == 1 ? "Checksums – \(items[0].lastPathComponent)" : "Checksums – \(items.count) items"
        present(title: title, view: ChecksumView(model: model), onClose: { model.stop() })
        model.run()
    }

    static func chooseAndShowChecksums() {
        Task { @MainActor in
            let items = await MacDialogs.chooseItems(title: "Choose files or folders to calculate checksums for", prompt: "Calculate")
            showChecksums(for: items)
        }
    }

    static func showBenchmark() {
        if let existing = open.first(where: { $0.identifier?.rawValue == "benchmark" }) {
            existing.makeKeyAndOrderFront(nil)
            return
        }
        let model = BenchmarkModel()
        let window = present(title: "7-Zip Benchmark", view: BenchmarkView(model: model), onClose: { model.stop() })
        window.identifier = NSUserInterfaceItemIdentifier("benchmark")
        model.run()
    }

    @discardableResult
    private static func present<V: View>(title: String, view: V, onClose: @escaping @MainActor () -> Void) -> NSWindow {
        let window = NSWindow(contentViewController: NSHostingController(rootView: view))
        window.title = title
        window.styleMask = [.titled, .closable, .resizable, .miniaturizable]
        window.isReleasedWhenClosed = false
        window.center()
        open.append(window)
        let delegate = ToolWindowDelegate { [weak window] in
            onClose()
            open.removeAll { $0 === window || window == nil }
            if let window { delegates[ObjectIdentifier(window)] = nil }
        }
        delegates[ObjectIdentifier(window)] = delegate
        window.delegate = delegate
        window.makeKeyAndOrderFront(nil)
        AppActivation.activate()
        return window
    }

    /// 7-Zip's output without its two-line banner and closing "Everything is Ok".
    nonisolated static func trimmedOutput(_ output: String) -> String {
        var lines = output.components(separatedBy: .newlines)
        if let scanning = lines.firstIndex(where: { $0.hasPrefix("Scanning") }) {
            lines.removeSubrange(0...min(scanning + 1, lines.count - 1))
        } else {
            lines.removeAll { $0.hasPrefix("7-Zip ") || $0.hasPrefix(" 64-bit") || $0.hasPrefix(" 32-bit") }
        }
        lines.removeAll { $0 == "Everything is Ok" }
        return lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

/// Tells ToolWindows when one of its windows closes.
@MainActor
fileprivate final class ToolWindowDelegate: NSObject, NSWindowDelegate {
    private let onClose: @MainActor () -> Void

    init(onClose: @escaping @MainActor () -> Void) {
        self.onClose = onClose
    }

    func windowWillClose(_ notification: Notification) {
        onClose()
    }
}

// MARK: - Checksums

struct ChecksumAlgorithm: Identifiable {
    /// The -scrc name.
    let id: String
    /// How Windows 7-Zip's CRC SHA menu shows it.
    let title: String
}

@MainActor
final class ChecksumModel: ObservableObject {
    static let algorithms: [ChecksumAlgorithm] = [
        ("CRC32", "CRC-32"), ("CRC64", "CRC-64"), ("XXH64", "XXH64"), ("MD5", "MD5"),
        ("SHA1", "SHA-1"), ("SHA256", "SHA-256"), ("SHA384", "SHA-384"), ("SHA512", "SHA-512"),
        ("SHA3-256", "SHA3-256"), ("BLAKE2sp", "BLAKE2sp"), ("*", "All of them"),
    ].map { ChecksumAlgorithm(id: $0.0, title: $0.1) }
    private static let defaultsKey = "ChecksumAlgorithm"

    let items: [URL]
    @Published var algorithm: String {
        didSet {
            UserDefaults.standard.set(algorithm, forKey: Self.defaultsKey)
            if algorithm != oldValue { run() }
        }
    }
    @Published private(set) var output = ""
    @Published private(set) var isRunning = false
    @Published var compareWith = ""

    private var task: Task<Void, Never>?
    private var generation = 0

    init(items: [URL]) {
        self.items = items
        let saved = UserDefaults.standard.string(forKey: Self.defaultsKey) ?? "SHA256"
        algorithm = Self.algorithms.contains { $0.id == saved } ? saved : "SHA256"
    }

    func run() {
        task?.cancel()
        generation += 1
        let current = generation
        isRunning = true
        output = "Calculating…"
        let arguments = ["h", "-scrc\(algorithm)", "-bsp0", "-spd", "--"] + items.map(\.path)
        task = Task { [weak self] in
            let text: String
            do {
                text = ToolWindows.trimmedOutput(try await SevenZipEngine.run(arguments))
            } catch SevenZipEngine.EngineError.cancelled {
                text = "Stopped."
            } catch {
                text = error.localizedDescription
            }
            guard let self, self.generation == current else { return }
            self.output = text
            self.isRunning = false
        }
    }

    func stop() {
        task?.cancel()
    }

    /// nil when there is nothing to compare; otherwise whether the pasted
    /// checksum appears in the results.
    var matches: Bool? {
        let wanted = compareWith.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !wanted.isEmpty, !isRunning else { return nil }
        return output.lowercased().contains(wanted)
    }
}

struct ChecksumView: View {
    @ObservedObject var model: ChecksumModel

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Picker("Checksum", selection: $model.algorithm) {
                    ForEach(ChecksumModel.algorithms) { Text($0.title).tag($0.id) }
                }
                .frame(width: 260)
                Spacer()
                if model.isRunning {
                    ProgressView().controlSize(.small)
                    Button("Stop") { model.stop() }
                }
                Button("Copy") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(model.output, forType: .string)
                }
                .disabled(model.isRunning)
            }
            ScrollView([.vertical, .horizontal]) {
                Text(model.output)
                    .font(.system(.body, design: .monospaced))
                    .textSelection(.enabled)
                    .fixedSize()
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                    .padding(8)
            }
            .background(Color(nsColor: .textBackgroundColor))
            .clipShape(RoundedRectangle(cornerRadius: 6))
            HStack {
                TextField("Paste a checksum to compare", text: $model.compareWith)
                    .textFieldStyle(.roundedBorder)
                if let matches = model.matches {
                    Label(matches ? "Match" : "No match", systemImage: matches ? "checkmark.circle.fill" : "xmark.octagon.fill")
                        .foregroundStyle(matches ? .green : .red)
                }
            }
        }
        .padding(14)
        .frame(minWidth: 620, minHeight: 320)
    }
}

// MARK: - Benchmark

@MainActor
final class BenchmarkModel: ObservableObject {
    @Published private(set) var output = ""
    @Published private(set) var isRunning = false
    @Published var threads = 0 // 0 = all
    private var task: Task<Void, Never>?
    private var generation = 0

    let cpuCount = max(1, ProcessInfo.processInfo.activeProcessorCount)

    func run() {
        task?.cancel()
        generation += 1
        let current = generation
        isRunning = true
        output = "Running the 7-Zip benchmark. This takes about half a minute…"
        var arguments = ["b"]
        if threads > 0 { arguments.append("-mmt\(threads)") }
        task = Task { [weak self] in
            let text: String
            do {
                text = ToolWindows.trimmedOutput(try await SevenZipEngine.run(arguments))
            } catch SevenZipEngine.EngineError.cancelled {
                text = "Stopped."
            } catch {
                text = error.localizedDescription
            }
            guard let self, self.generation == current else { return }
            self.output = text
            self.isRunning = false
        }
    }

    func stop() {
        task?.cancel()
    }
}

struct BenchmarkView: View {
    @ObservedObject var model: BenchmarkModel

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Picker("Threads", selection: $model.threads) {
                    Text("All (\(model.cpuCount))").tag(0)
                    ForEach(1...model.cpuCount, id: \.self) { Text("\($0)").tag($0) }
                }
                .frame(width: 180)
                Spacer()
                if model.isRunning {
                    ProgressView().controlSize(.small)
                    Button("Stop") { model.stop() }
                } else {
                    Button("Run Again") { model.run() }
                }
            }
            ScrollView([.vertical, .horizontal]) {
                Text(model.output)
                    .font(.system(.body, design: .monospaced))
                    .textSelection(.enabled)
                    .fixedSize()
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                    .padding(8)
            }
            .background(Color(nsColor: .textBackgroundColor))
            .clipShape(RoundedRectangle(cornerRadius: 6))
            Text("Higher MIPS ratings mean a faster Mac. Compare with results from 7-Zip on other computers.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(14)
        .frame(minWidth: 640, minHeight: 360)
    }
}
