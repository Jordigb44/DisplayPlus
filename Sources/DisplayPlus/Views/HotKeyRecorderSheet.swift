import AppKit
import Carbon.HIToolbox
import SwiftUI

struct HotKeyRecorderSheet: View {
    let action: HotKeyManager.Action
    let currentCombo: HotKeyCombo
    let validate: (HotKeyCombo) -> String?
    let onSave: (HotKeyCombo) -> Void
    let onReset: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var captured: HotKeyCombo?
    @State private var errorMessage: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Nuevo atajo")
                    .font(.title3.weight(.semibold))
                Text(action.title)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color.primary.opacity(0.045))

                VStack(spacing: 10) {
                    Image(systemName: "keyboard")
                        .font(.title2)
                        .foregroundStyle(.secondary)

                    if let captured {
                        Text("Nueva combinación")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        keyCaps(for: captured, highlighted: true)
                    } else {
                        Text("Pulsa la combinación de teclas")
                            .font(.callout.weight(.medium))
                        Text("Debe incluir ⌃, ⌥ o ⌘ · Esc para cancelar")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .frame(height: 132)
            .overlay(
                HotKeyRecorderView { event in
                    handle(event)
                }
            )

            HStack(spacing: 8) {
                Text("Actual:")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                keyCaps(for: currentCombo, highlighted: false)
            }

            if let errorMessage {
                Label(errorMessage, systemImage: "exclamationmark.triangle")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }

            HStack {
                Button("Restablecer predeterminado") {
                    onReset()
                    dismiss()
                }
                .controlSize(.small)

                Spacer()

                Button("Cancelar") {
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)

                Button("Guardar") {
                    save()
                }
                .buttonStyle(.borderedProminent)
                .disabled(captured == nil)
            }
        }
        .padding(20)
        .frame(width: 440)
        .onAppear {
            AppDelegate.shared?.suspendHotKeys()
        }
        .onDisappear {
            AppDelegate.shared?.resumeHotKeys()
        }
    }

    private func handle(_ event: NSEvent) {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let hasCommandModifier = flags.contains(.control)
            || flags.contains(.option)
            || flags.contains(.command)

        if event.keyCode == UInt16(kVK_Escape) && !hasCommandModifier {
            dismiss()
            return
        }

        guard let combo = HotKeyCombo.from(event: event) else {
            errorMessage = "El atajo debe incluir al menos ⌃, ⌥ o ⌘."
            return
        }

        captured = combo
        errorMessage = nil
    }

    private func save() {
        guard let captured else { return }
        if let message = validate(captured) {
            errorMessage = message
            return
        }
        onSave(captured)
        dismiss()
    }

    @ViewBuilder
    private func keyCaps(for combo: HotKeyCombo, highlighted: Bool) -> some View {
        HStack(spacing: 4) {
            ForEach(combo.modifierSymbols, id: \.self) { symbol in
                KeyCap(text: symbol)
            }
            KeyCap(text: combo.keyLabel)
        }
        .opacity(highlighted ? 1 : 0.8)
    }
}

private struct HotKeyRecorderView: NSViewRepresentable {
    let onKeyDown: (NSEvent) -> Void

    func makeNSView(context: Context) -> KeyCaptureView {
        let view = KeyCaptureView()
        view.onKeyDown = onKeyDown
        return view
    }

    func updateNSView(_ nsView: KeyCaptureView, context: Context) {
        nsView.onKeyDown = onKeyDown
    }
}

private final class KeyCaptureView: NSView {
    var onKeyDown: ((NSEvent) -> Void)?

    override var acceptsFirstResponder: Bool { true }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.window?.makeFirstResponder(self)
        }
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
    }

    override func keyDown(with event: NSEvent) {
        onKeyDown?(event)
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard event.type == .keyDown else { return false }
        onKeyDown?(event)
        return true
    }
}
