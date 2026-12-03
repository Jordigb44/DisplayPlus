import AppKit

/// AppKit entry point. Display+ runs as a menu-bar (and optionally Dock) app,
/// so it owns its windows and status item directly instead of relying on a
/// SwiftUI scene lifecycle.
///
/// When CLI arguments are provided (e.g. `--status`, `--set-brightness`), the
/// app executes the command and exits without opening the graphical interface.
@main
enum DisplayPlusApp {
    @MainActor
    static func main() {
        // If a CLI command was provided, run it and exit without showing the UI.
        if CLIController.shared.run(arguments: CommandLine.arguments) {
            // Terminate immediately so no GUI window or menu-bar icon appears.
            exit(0)
        }

        let application = NSApplication.shared
        let delegate = AppDelegate()
        Self.delegate = delegate
        application.delegate = delegate
        application.run()
    }

    @MainActor private static var delegate: AppDelegate?
}
