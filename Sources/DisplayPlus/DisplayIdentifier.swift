import AppKit
import SwiftUI

/// Briefly paints a big number and the display name on every screen so you can
/// tell which physical monitor corresponds to which entry in the menu.
@MainActor
final class DisplayIdentifier {
    static let shared = DisplayIdentifier()

    private var panels: [CGDirectDisplayID: NSPanel] = [:]
    private var hideWork: DispatchWorkItem?
    private var generation = 0

    private init() {}

    func identify(_ displays: [DisplayState]) {
        guard !displays.isEmpty else { return }

        hideWork?.cancel()
        generation += 1
        let currentGeneration = generation
        dismiss()

        let ordered = DisplayManager.shared.displays

        for (fallbackIndex, display) in displays.enumerated() {
            guard let screen = NSScreen.screen(for: display.id) else { continue }

            let number = (ordered.firstIndex(where: { $0.id == display.id }) ?? fallbackIndex) + 1
            let view = DisplayIdentifierView(
                number: number,
                name: display.displayName,
                resolution: display.modeSummary,
                isMain: display.isMain,
                isMirrored: display.isMirrored
            )

            let panel = NSPanel(
                contentRect: screen.frame,
                styleMask: [.borderless, .nonactivatingPanel],
                backing: .buffered,
                defer: false
            )
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.hasShadow = false
            panel.level = NSWindow.Level(rawValue: NSWindow.Level.screenSaver.rawValue + 2)
            panel.ignoresMouseEvents = true
            panel.hidesOnDeactivate = false
            panel.isReleasedWhenClosed = false
            panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
            panel.contentView = NSHostingView(rootView: view)
            panel.setFrame(screen.frame, display: true)
            panel.alphaValue = 0
            panel.orderFrontRegardless()

            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.15
                panel.animator().alphaValue = 1
            }

            panels[display.id] = panel
        }

        let work = DispatchWorkItem { [weak self] in
            Task { @MainActor in
                self?.fadeOut(generation: currentGeneration)
            }
        }
        hideWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.2, execute: work)
    }

    private func fadeOut(generation: Int) {
        guard generation == self.generation, !panels.isEmpty else { return }

        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.35
            for panel in panels.values {
                panel.animator().alphaValue = 0
            }
        } completionHandler: { [weak self] in
            Task { @MainActor in
                self?.dismiss(generation: generation)
            }
        }
    }

    private func dismiss(generation: Int? = nil) {
        if let generation, generation != self.generation { return }
        for panel in panels.values {
            panel.orderOut(nil)
            panel.close()
        }
        panels.removeAll()
    }
}

private struct DisplayIdentifierView: View {
    let number: Int
    let name: String
    let resolution: String
    let isMain: Bool
    let isMirrored: Bool

    var body: some View {
        ZStack {
            Color.black.opacity(0.62)

            VStack(spacing: 18) {
                Text("\(number)")
                    .font(.system(size: 180, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)

                Text(name)
                    .font(.system(size: 38, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white)

                HStack(spacing: 18) {
                    Label(resolution, systemImage: "rectangle.inset.filled")
                    if isMain {
                        Label("Principal", systemImage: "star.fill")
                    }
                    if isMirrored {
                        Label("Duplicada", systemImage: "rectangle.on.rectangle")
                    }
                }
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(.white.opacity(0.8))
            }
            .padding(40)
        }
        .ignoresSafeArea()
    }
}
