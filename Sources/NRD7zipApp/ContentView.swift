import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @State private var selectedFiles: [URL] = []
    @State private var showingFilePicker = false

    var body: some View {
        VStack(spacing: 20) {
            Image(systemName: "archivebox")
                .font(.system(size: 44))
                .foregroundStyle(.tint)

            Text("NRD7zip")
                .font(.largeTitle.bold())

            Text("A native macOS home for the 7-Zip engine.")
                .foregroundStyle(.secondary)

            GroupBox {
                VStack(spacing: 12) {
                    if selectedFiles.isEmpty {
                        Text("Choose files to get started. Archive creation and extraction will be enabled when the 7-Zip engine is integrated.")
                            .multilineTextAlignment(.center)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: 440)
                    } else {
                        List(selectedFiles, id: \.self) { file in
                            Label(file.lastPathComponent, systemImage: "doc")
                        }
                        .frame(minHeight: 90, maxHeight: 180)
                    }

                    HStack {
                        Button("Add Files…", systemImage: "plus") {
                            showingFilePicker = true
                        }
                        .keyboardShortcut("o", modifiers: .command)

                        if !selectedFiles.isEmpty {
                            Button("Clear") {
                                selectedFiles.removeAll()
                            }
                        }
                    }
                }
                .padding(8)
                .frame(maxWidth: .infinity, minHeight: 150)
            }

            Text("Starter app — archive operations are not connected yet.")
                .font(.footnote)
                .foregroundStyle(.tertiary)
        }
        .padding(32)
        .fileImporter(
            isPresented: $showingFilePicker,
            allowedContentTypes: [.item],
            allowsMultipleSelection: true,
            onCompletion: handleFileImport
        )
    }

    private func handleFileImport(_ result: Result<[URL], Error>) {
        guard case let .success(urls) = result else { return }
        selectedFiles.append(contentsOf: urls.filter { !selectedFiles.contains($0) })
    }
}
