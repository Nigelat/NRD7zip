import Foundation
import SwiftUI

@main
struct NRD7zipApp: App {
    init() {
        // A write to a closed pipe must surface as an error, never kill the app.
        signal(SIGPIPE, SIG_IGN)
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
        }
    }
}
