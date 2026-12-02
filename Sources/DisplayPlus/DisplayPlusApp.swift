import AppKit

/// AppKit entry point. Display+ runs as a menu-bar (and optionally Dock) app,
/// so it owns its windows and status item directly instead of relying on a
/// SwiftUI scene lifecycle.
@main
enum DisplayPlusApp {
    @MainActor
    static func main() {
        let application = NSApplication.shared
        let delegate = AppDelegate()
        Self.delegate = delegate
        application.delegate = delegate
        application.run()
    }

    @MainActor private static var delegate: AppDelegate?
}
