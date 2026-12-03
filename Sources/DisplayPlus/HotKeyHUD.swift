import AppKit
import SwiftUI

/// Small floating HUD shown when using a global hotkey.
@MainActor
final class HotKeyHUD {
    static let shared = HotKeyHUD()

    private var panel: NSPanel?
    private var hideWork: DispatchWorkItem?

    private let standardSize = NSSize(width: 250, height: 100)
    private let brightnessSize = NSSize(width: 260, height: 48)

    func show(display: DisplayState,
              caption: String? = nil,
              value: Double? = nil,
              icon: String = "sun.max.fill") {
        let shownValue = value ?? display.brightness
        present(
            AnyView(
                HUDView(
                    title: display.displayName,
                    value: shownValue,
                    caption: caption ?? "Brillo \(display.brightnessKind.label)",
                    icon: icon
                )
            ),
            size: standardSize,
            screenID: display.id,
            bottomOffset: 96,
            duration: 1.4
        )
    }

    /// HUD compacto tipo OSD nativo para cambios de brillo desde el CLI.
    /// Se muestra 2 segundos en la parte inferior central, sobre el Dock.
    func showBrightness(display: DisplayState, duration: TimeInterval = 2.0) {
        present(
            AnyView(BrightnessHUDView(value: display.brightness)),
            size: brightnessSize,
            screenID: display.id,
            bottomOffset: 24,
            duration: duration
        )
    }

    func flash(title: String = "Display+",
               caption: String,
               icon: String = "keyboard") {
        present(
            AnyView(HUDView(title: title, value: nil, caption: caption, icon: icon)),
            size: standardSize,
            screenID: NSScreen.main?.displayID,
            bottomOffset: 96,
            duration: 1.4
        )
    }

    private func present(_ view: AnyView,
                         size: NSSize,
                         screenID: CGDirectDisplayID?,
                         bottomOffset: CGFloat,
                         duration: TimeInterval) {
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
                y: frame.minY + bottomOffset
            )
            panel.setFrame(NSRect(origin: origin, size: size), display: true)
        }

        panel.alphaValue = 1
        panel.orderFrontRegardless()

        let fadeDuration: TimeInterval = 0.25
        let work = DispatchWorkItem { [weak self] in
            guard let self, let panel = self.panel else { return }
            NSAnimationContext.runAnimationGroup { context in
                context.duration = fadeDuration
                panel.animator().alphaValue = 0
            } completionHandler: { [weak self] in
                Task { @MainActor in
                    self?.panel?.orderOut(nil)
                }
            }
        }
        hideWork = work
        let delay = max(0, duration - fadeDuration)
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }
}

/// OSD compacto de brillo, inspirado en el indicador nativo de macOS.
private struct BrightnessHUDView: View {
    let value: Double

    private var clamped: Double { min(1, max(0, value)) }
    private var percent: Int { Int((clamped * 100).rounded()) }

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "sun.max.fill")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 48)

            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.black.opacity(0.38))
                    Capsule()
                        .fill(Color.white)
                        .frame(width: max(0, proxy.size.width * CGFloat(clamped)))
                }
            }
            .frame(height: 5)

            Text("\(percent) %")
                .font(.system(.subheadline, design: .rounded).weight(.semibold).monospacedDigit())
                .foregroundStyle(.white)
                .frame(width: 48, alignment: .trailing)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 10)
        .frame(width: 260, height: 48)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(.ultraThinMaterial)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.white.opacity(0.18), lineWidth: 1)
        )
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
