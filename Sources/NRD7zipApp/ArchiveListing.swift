import Foundation

/// One item inside an archive, as reported by `7zz l -slt`.
struct ArchiveEntry: Identifiable, Hashable {
    /// The path inside the archive. It is unique, so it doubles as the identity.
    let path: String
    let size: Int64?
    let packedSize: Int64?
    let modified: String
    let isFolder: Bool
    let isEncrypted: Bool

    var id: String { path }

    var name: String {
        path.split(separator: "/").last.map(String.init) ?? path
    }

    var displaySize: String {
        guard !isFolder, let size else { return "" }
        return ByteCountFormatter.string(fromByteCount: size, countStyle: .file)
    }
}

enum ArchiveListing {
    /// Parses the technical listing printed by `7zz l -slt`.
    ///
    /// The output has an archive-level block, a line of dashes, and then one
    /// block of `Key = Value` lines per entry, separated by blank lines.
    static func parse(_ output: String) -> [ArchiveEntry] {
        let lines = output.components(separatedBy: .newlines)
        guard let separator = lines.firstIndex(where: { $0.hasPrefix("----------") }) else {
            return []
        }

        var entries: [ArchiveEntry] = []
        var fields: [String: String] = [:]

        func flush() {
            defer { fields.removeAll() }
            guard let path = fields["Path"], !path.isEmpty else { return }
            let attributes = fields["Attributes"] ?? ""
            entries.append(ArchiveEntry(
                path: path,
                size: fields["Size"].flatMap { Int64($0) },
                packedSize: fields["Packed Size"].flatMap { Int64($0) },
                modified: shortDate(fields["Modified"] ?? ""),
                isFolder: fields["Folder"] == "+" || attributes.hasPrefix("D"),
                isEncrypted: fields["Encrypted"] == "+"
            ))
        }

        for line in lines[(separator + 1)...] {
            if line.trimmingCharacters(in: .whitespaces).isEmpty {
                flush()
                continue
            }
            guard let range = line.range(of: " = ") else {
                // Keys with empty values are printed as "Key = " and may lose the
                // trailing space; anything else is a status line we can ignore.
                if line.hasSuffix(" =") {
                    fields[String(line.dropLast(2))] = ""
                }
                continue
            }
            let key = String(line[..<range.lowerBound])
            let value = String(line[range.upperBound...])
            if key == "Path", fields["Path"] != nil {
                // A new entry started without a blank line in between.
                flush()
            }
            fields[key] = value
        }
        flush()
        return entries
    }

    /// The archive's own properties (Type, Physical Size, Method, Solid…),
    /// printed by `7zz l -slt` between the "--" line and the line of dashes.
    static func properties(_ output: String) -> [(key: String, value: String)] {
        let lines = output.components(separatedBy: .newlines)
        guard let start = lines.firstIndex(of: "--") else { return [] }
        var result: [(key: String, value: String)] = []
        for line in lines[(start + 1)...] {
            if line.hasPrefix("----------") { break }
            guard let range = line.range(of: " = ") else { continue }
            let key = String(line[..<range.lowerBound])
            let value = String(line[range.upperBound...])
            guard !value.isEmpty else { continue }
            result.append((key: key, value: value))
        }
        return result
    }

    /// "2026-12-06 16:18:52.1090531" becomes "2026-12-06 16:18".
    private static func shortDate(_ value: String) -> String {
        guard value.count >= 16 else { return value }
        return String(value.prefix(16))
    }
}
