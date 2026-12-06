import AppKit
import SwiftUI

/// Everything the About window shows, kept in one place so it is easy to update.
enum AboutInfo {
    static let appName = "NRD7zip"
    static let description = "A native Mac front end for the 7-Zip archiver. Opens, tests, extracts and creates 7z, zip and other archives."
    static let author = "Nigel R. Durrant"
    static let creditLine = "Built with the help of Claude (Anthropic)"
    static let builtWith = "Built with Swift, SwiftUI and AppKit"
    static let engineLine = "Uses the 7-Zip engine by Igor Pavlov (7-zip.org)"
    static let quote = "\u{201C}You know how long I want to make another program.\u{201D}"

    /// Logo file that scripts/make-app.sh copies into Contents/Resources.
    static let logoResourceName = "NRDLogo"
    /// Small red NRD wordmark shown beside the OK button. macOS reads SVG
    /// images from version 14; on macOS 13 the mark is simply left out.
    static let markResourceName = "NRDMark"

    static var bogota: TimeZone { TimeZone(identifier: "America/Bogota") ?? TimeZone(secondsFromGMT: -5 * 3600)! }

    /// When the app was built. make-app.sh stamps NRDBuildDate (ISO 8601, UTC)
    /// into Info.plist; swift run / Xcode builds fall back to the executable's date.
    static var buildDate: Date {
        if let stamp = Bundle.main.object(forInfoDictionaryKey: "NRDBuildDate") as? String,
           let date = ISO8601DateFormatter().date(from: stamp) {
            return date
        }
        if let path = Bundle.main.executablePath,
           let attributes = try? FileManager.default.attributesOfItem(atPath: path),
           let date = attributes[.modificationDate] as? Date {
            return date
        }
        return Date()
    }

    /// `YYYY-MM-DD HH:MM (Bogota time)`
    static func buildLine(for date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = bogota
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        return "\(formatter.string(from: date)) (Bogota time)"
    }

    /// The copyright year is the build year (in Bogota), never a fixed year.
    static func copyright(for date: Date) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = bogota
        return "\u{00A9} \(calendar.component(.year, from: date)) \(author). All rights reserved."
    }

    /// Which of the three apps this is, from NRDBuildFlavor in Info.plist.
    static var flavor: String {
        switch Bundle.main.object(forInfoDictionaryKey: "NRDBuildFlavor") as? String {
        case "Universal": return "Universal, 64-bit"
        case "AppleSilicon": return "Apple Silicon, 64-bit"
        case "Intel": return "Intel, 64-bit"
        default:
            #if arch(arm64)
            return "Apple Silicon, 64-bit, dev build"
            #else
            return "Intel, 64-bit, dev build"
            #endif
        }
    }

    static var versionLine: String { "Version \(AppInfo.version) (\(flavor))" }

    static var logo: NSImage {
        if let url = Bundle.main.url(forResource: logoResourceName, withExtension: "png"),
           let image = NSImage(contentsOf: url) {
            return image
        }
        return NSApp.applicationIconImage ?? NSImage()
    }

    static var mark: NSImage? {
        guard let url = Bundle.main.url(forResource: markResourceName, withExtension: "svg"),
              let image = NSImage(contentsOf: url), image.isValid else { return nil }
        return image
    }
}

struct AboutView: View {
    let close: () -> Void
    private let date = AboutInfo.buildDate

    var body: some View {
        VStack(spacing: 0) {
            Image(nsImage: AboutInfo.logo)
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: .fit)
                .frame(maxWidth: 160, maxHeight: 160)
                .accessibilityLabel("NRD logo")
                .padding(.bottom, 12)

            Text(AboutInfo.appName)
                .font(.system(size: 26, weight: .bold))
            Text(AboutInfo.versionLine)
                .foregroundStyle(.secondary)
                .padding(.top, 2)
            Text(AboutInfo.description)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 10)

            Divider().padding(.vertical, 14)

            Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 6) {
                row("Author", AboutInfo.author)
                row("Copyright", AboutInfo.copyright(for: date))
                row("Build", AboutInfo.buildLine(for: date))
            }

            Divider().padding(.vertical, 14)

            VStack(spacing: 3) {
                Text(AboutInfo.creditLine)
                Text(AboutInfo.builtWith)
                Text(AboutInfo.engineLine)
            }
            .italic()
            .foregroundStyle(.secondary)
            .font(.callout)

            Text(AboutInfo.quote)
                .italic()
                .foregroundStyle(Color(red: 0.85, green: 0.42, blue: 0.10))
                .multilineTextAlignment(.center)
                .padding(.top, 12)

            HStack {
                if let mark = AboutInfo.mark {
                    Image(nsImage: mark)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(height: 28)
                        .accessibilityLabel("NRD")
                }
                Spacer()
                Button("OK", action: close)
                    .keyboardShortcut(.defaultAction)
                    .frame(minWidth: 80)
            }
            .padding(.top, 16)
        }
        .padding(24)
        .frame(width: 440)
        .textSelection(.enabled)
        // Esc closes the window, like OK.
        .background(Button("", action: close).keyboardShortcut(.cancelAction).opacity(0))
    }

    @ViewBuilder
    private func row(_ label: String, _ value: String) -> some View {
        GridRow {
            Text(label).foregroundStyle(.secondary).gridColumnAlignment(.trailing)
            Text(value).bold()
        }
    }
}

/// Opens the About window from NRD7zip > About NRD7zip. One window is reused.
@MainActor
final class AboutWindowController {
    static let shared = AboutWindowController()
    private var window: NSWindow?

    func show() {
        if window == nil {
            let hosting = NSHostingController(rootView: AboutView { [weak self] in self?.window?.close() })
            let window = NSWindow(contentViewController: hosting)
            window.title = "About \(AboutInfo.appName)"
            window.styleMask = [.titled, .closable]
            window.isReleasedWhenClosed = false
            window.center()
            self.window = window
        }
        window?.makeKeyAndOrderFront(nil)
        AppActivation.activate()
    }
}
