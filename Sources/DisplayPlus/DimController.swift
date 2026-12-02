import AppKit
import CoreGraphics

/// Draws a click-through black overlay on top of each display for software dimming.
final class DimController {
    static let shared = DimController()

    private var windows: [CGDirectDisplayID: NSWindow] = [:]

    func sync(with displays: [DisplayState]) {
        let activeIDs = Set(displays.map(\.id))

        for display in displays {
            setAlpha(display.overlayAlpha, for: display.id)
        }

        for id in Array(windows.keys) where !activeIDs.contains(id) {
            removeWindow(for: id)
        }
    }

    func setAlpha(_ alpha: Double, for displayID: CGDirectDisplayID) {
        guard let screen = NSScreen.screen(for: displayID) else {
            removeWindow(for: displayID)
            return
        }

        let clamped = min(1, max(0, alpha))
        guard let window = window(for: screen, displayID: displayID) else { return }

        if window.frame != screen.frame {
            window.setFrame(screen.frame, display: true)
        }

        window.alphaValue = CGFloat(clamped)
        if clamped > 0.001 {
            window.orderFrontRegardless()
        } else {
            window.orderOut(nil)
        }
    }

    func rebuildFrames() {
        for (displayID, window) in Array(windows) {
            guard let screen = NSScreen.screen(for: displayID) else {
                removeWindow(for: displayID)
                continue
            }
            window.setFrame(screen.frame, display: true)
        }
    }

    func tearDown() {
        for window in windows.values {
            window.orderOut(nil)
            window.close()
        }
        windows.removeAll()
    }

    private func window(for screen: NSScreen, displayID: CGDirectDisplayID) -> NSWindow? {
        if let existing = windows[displayID] {
            return existing
        }

        let window = NSWindow(
            contentRect: screen.frame,
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        // Keep the overlay above normal windows but below the menu bar and
        // Dock, so the user can always turn a blackout off again.
        window.level = .floating
        window.isOpaque = false
        window.backgroundColor = .black
        window.hasShadow = false
        window.ignoresMouseEvents = true
        window.isMovable = false
        window.isReleasedWhenClosed = false
        window.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        window.alphaValue = 0
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true

        let view = NSView(frame: NSRect(origin: .zero, size: screen.frame.size))
        view.autoresizingMask = [.width, .height]
        view.wantsLayer = true
        view.layer?.backgroundColor = NSColor.black.cgColor
        window.contentView = view

        windows[displayID] = window
        return window
    }

    private func removeWindow(for displayID: CGDirectDisplayID) {
        guard let window = windows.removeValue(forKey: displayID) else { return }
        window.orderOut(nil)
        window.close()
    }
}
