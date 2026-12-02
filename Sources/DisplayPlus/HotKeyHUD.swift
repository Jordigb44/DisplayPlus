import AppKit
import SwiftUI

/// Small floating HUD shown when using a global hotkey.
@MainActor
final class HotKeyHUD {
    static let shared = HotKeyHUD()

    private var panel: NSPanel?
    private var hideWork: DispatchWorkItem?

    private let size = NSSize(width: 250, height: 84)

    func show(display: DisplayState,
              caption: String? = nil,
              value: Double? = nil,
              icon: String = "sun.max.fill") {
        let shownValue = value ?? display.brightness
        present(
            HUDView(
                title: display.displayName,
                value: shownValue,
                caption: caption ?? "Brillo \(display.brightnessKind.label)",
                icon: icon
            ),
            screenID: display.id
        )
    }

    func flash(title: String = "Display+",
               caption: String,
               icon: String = "keyboard") {
        present(
            HUDView(title: title, value: nil, caption: caption, icon: icon),
            screenID: NSScreen.main?.displayID
        )
    }

    private func present(_ view: HUDView, screenID: CGDirectDisplayID?) {
        hideWork?.cancel()

        let panel: NSPanel
        if let existing = self.panel {
            panel = existing
            panel.contentView = NSHostingView(rootView: view)
        } else {
            let created = NSPanel(
                contentRect: NSRect(origin: .zero, size: size),
                styleMask: [.borderless, .nonactivatingPanel],
                backing: .buffered,
                defer: false
            )
            created.isOpaque = false
            created.backgroundColor = .clear
            created.hasShadow = true
            created.level = NSWindow.Level(rawValue: NSWindow.Level.screenSaver.rawValue + 1)
            created.ignoresMouseEvents = true
            created.hidesOnDeactivate = false
            created.isReleasedWhenClosed = false
            created.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
            created.contentView = NSHostingView(rootView: view)
            self.panel = created
            panel = created
        }

        let screen = screenID.flatMap { NSScreen.screen(for: $0) } ?? NSScreen.main
        if let screen {
            let frame = screen.visibleFrame
            let origin = NSPoint(
                x: frame.midX - size.width / 2,
                y: frame.minY + 96
            )
            panel.setFrame(NSRect(origin: origin, size: size), display: true)
        }

        panel.alphaValue = 1
        panel.orderFrontRegardless()

        let work = DispatchWorkItem { [weak self] in
            guard let self, let panel = self.panel else { return }
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.25
                panel.animator().alphaValue = 0
            } completionHandler: { [weak self] in
                Task { @MainActor in
                    self?.panel?.orderOut(nil)
                }
            }
        }
        hideWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.4, execute: work)
    }
}

private struct HUDView: View {
    let title: String
    let value: Double?
    let caption: String
    let icon: String
    var action: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .foregroundStyle(value.map { $0 > 0.5 ? Color.orange : Color.yellow } ?? Color.yellow)
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                Spacer(minLength: 6)
                if let value {
                    Text("\(Int((min(1, max(0, value)) * 100).rounded())) %")
                        .font(.subheadline.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }

            if let value {
                ProgressView(value: min(1, max(0, value)))
                    .progressViewStyle(.linear)
            }

            if let action {
                Text(action)
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Text(caption)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .padding(14)
        .frame(width: 250, height: 100, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(.ultraThinMaterial)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(Color.white.opacity(0.18), lineWidth: 1)
        )
    }
}
