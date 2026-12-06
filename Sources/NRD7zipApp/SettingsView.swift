import AppKit
import SwiftUI

/// NRD7zip > Settings… (Windows 7-Zip: Tools > Options).
struct SettingsView: View {
    @State private var options = ExtractOptions.saved()
    @State private var refreshed = false

    var body: some View {
        Form {
            Section {
                Picker("Overwrite mode:", selection: $options.overwriteMode) {
                    ForEach(ExtractOptions.OverwriteMode.allCases) { Text($0.rawValue).tag($0) }
                }
                Picker("Path mode:", selection: $options.pathMode) {
                    ForEach(ExtractOptions.PathMode.allCases) { Text($0.rawValue).tag($0) }
                }
                Toggle("Eliminate duplication of root folder", isOn: $options.eliminateDuplicateRoot)
                Toggle("Also extract the .tar inside .tar.gz, .tgz, .tar.xz…", isOn: $options.extractInnerTar)
                Toggle("Show the extracted files in Finder", isOn: $options.showInFinder)
            } header: {
                Text("Extracting")
            } footer: {
                Text("Used by Extract Here, Extract to Own Folder and the Extract window.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section {
                Text("Right-click files in Finder to see the NRD7zip items. The extract and test items only appear on archives. If macOS groups them under Quick Actions or Services, or you want fewer of them, turn items on or off in System Settings > Keyboard > Keyboard Shortcuts… > Services > Files and Folders.")
                    .fixedSize(horizontal: false, vertical: true)
                HStack {
                    Button("Open Keyboard Settings…") { openKeyboardSettings() }
                    Button("Refresh Finder Menu") {
                        refreshServices()
                        refreshed = true
                    }
                    if refreshed {
                        Text("Done").foregroundStyle(.secondary)
                    }
                }
            } header: {
                Text("Finder right-click menu")
            }
        }
        .formStyle(.grouped)
        .frame(width: 540)
        .onChange(of: options) { $0.save() }
    }

    private func openKeyboardSettings() {
        let candidates = [
            "x-apple.systempreferences:com.apple.Keyboard-Settings.extension",
            "x-apple.systempreferences:com.apple.preference.keyboard?Shortcuts",
        ]
        for candidate in candidates {
            if let url = URL(string: candidate), NSWorkspace.shared.open(url) { return }
        }
    }

    /// Asks macOS to re-read the app's Finder items, like `pbs -flush`.
    private func refreshServices() {
        NSUpdateDynamicServices()
        let pbs = URL(fileURLWithPath: "/System/Library/CoreServices/pbs")
        guard FileManager.default.isExecutableFile(atPath: pbs.path) else { return }
        let process = Process()
        process.executableURL = pbs
        process.arguments = ["-flush"]
        try? process.run()
    }
}
