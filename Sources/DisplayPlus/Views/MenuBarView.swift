import AppKit
import SwiftUI

struct MenuBarView: View {
    @EnvironmentObject private var manager: DisplayManager
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var presets: PresetStore

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            Divider()

            if manager.displays.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "display.slash")
                        .font(.title2)
                        .foregroundStyle(.secondary)
                    Text("No se detectaron pantallas")
                        .font(.subheadline)
                }
                .frame(maxWidth: .infinity)
                .padding(24)
            } else {
                ScrollView {
                    VStack(spacing: 8) {
                        if manager.displays.count > 1 {
                            MenuAllDisplaysCard()
                                .environmentObject(manager)
                                .environmentObject(settings)
                        }

                        ForEach(manager.displays) { display in
                            MenuDisplayRow(display: display)
                                .environmentObject(manager)
                        }
                    }
                    .padding(12)
                }
                .frame(maxHeight: 440)

                Divider()

                Menu {
                    Button(
                        SystemAppearance.shared.isDarkMode ? "Desactivar modo oscuro" : "Activar modo oscuro"
                    ) {
                        _ = SystemAppearance.shared.setDarkMode(!SystemAppearance.shared.isDarkMode)
                    }
                    Button(
                        SystemAppearance.shared.isNightShiftEnabled ? "Deshabilitar Night Shift" : "Habilitar Night Shift"
                    ) {
                        _ = SystemAppearance.shared.setNightShift(!SystemAppearance.shared.isNightShiftEnabled)
                    }
                    Button(
                        SystemAppearance.shared.isTrueToneAvailable
                            ? (SystemAppearance.shared.isTrueToneEnabled ? "Desactivar True Tone" : "Activar True Tone")
                            : "True Tone no está disponible"
                    ) {
                        if SystemAppearance.shared.isTrueToneAvailable {
                            _ = SystemAppearance.shared.setTrueTone(!SystemAppearance.shared.isTrueToneEnabled)
                        }
                    }
                } label: {
                    Label("Apariencia", systemImage: "circle.lefthalf.filled")
                }
                .menuStyle(.borderlessButton)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)

                Divider()

                if !presets.presets.isEmpty {
                    Menu {
                        ForEach(Array(presets.presets.enumerated()), id: \.element.id) { index, preset in
                            let shortcut = HotKeyManager.Action.presetAction(at: index)
                                .map { settings.combo(for: $0).displayString }
                            Button(shortcut.map { "\(preset.name)  \($0)" } ?? preset.name) {
                                manager.apply(preset)
                            }
                        }
                    } label: {
                        Label("Aplicar preset", systemImage: "slider.horizontal.3")
                    }
                    .menuStyle(.borderlessButton)
                    .padding(.horizontal, 12)
                    .padding(.top, 8)
                }
            }

            footer
        }
        .frame(width: 370)
        .alert("Display+", isPresented: Binding(
            get: { manager.globalError != nil },
            set: { if !$0 { manager.globalError = nil } }
        )) {
            Button("OK", role: .cancel) { manager.globalError = nil }
        } message: {
            Text(manager.globalError ?? "")
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Image(systemName: "display.2")
                .font(.title3)
                .foregroundStyle(.tint)
            Text("Display+")
                .font(.headline)

            Spacer()

            if manager.isScanningDDC {
                ProgressView()
                    .controlSize(.small)
            }

            Button {
                manager.refresh()
            } label: {
                Image(systemName: "arrow.clockwise")
            }
            .buttonStyle(.borderless)
            .help("Actualizar pantallas")

            Button {
                AppDelegate.shared?.showSettingsWindow()
            } label: {
                Image(systemName: "gearshape")
            }
            .buttonStyle(.borderless)
            .help("Ajustes")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    private var footer: some View {
        HStack(spacing: 10) {
            Button {
                AppDelegate.shared?.showMainWindow()
            } label: {
                Label("Abrir Display+", systemImage: "macwindow")
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)

            Spacer()

            Button {
                manager.sleepDisplays()
            } label: {
                Image(systemName: "moon.zzz")
            }
            .buttonStyle(.borderless)
            .help("Dormir pantallas")

            Button {
                NSApp.terminate(nil)
            } label: {
                Image(systemName: "power")
            }
            .buttonStyle(.borderless)
            .help("Salir")
        }
        .padding(12)
    }
}

private struct MenuAllDisplaysCard: View {
    @EnvironmentObject private var manager: DisplayManager
    @EnvironmentObject private var settings: AppSettings

    var body: some View {
        if let reference = manager.displays.first(where: { $0.isMain }) ?? manager.displays.first {
            MenuAllDisplaysControls(reference: reference)
                .environmentObject(manager)
                .environmentObject(settings)
        }
    }
}

private struct MenuAllDisplaysControls: View {
    @ObservedObject var reference: DisplayState
    @EnvironmentObject private var manager: DisplayManager
    @EnvironmentObject private var settings: AppSettings

    private var allBlackedOut: Bool {
        !manager.displays.isEmpty && manager.displays.allSatisfy(\.blackout)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "display.2")
                    .foregroundStyle(.tint)
                Text("Todos los monitores")
                    .font(.subheadline.weight(.semibold))

                Spacer()

                Toggle("", isOn: $settings.syncBrightness)
                    .toggleStyle(.switch)
                    .controlSize(.mini)
                    .labelsHidden()
                    .help("Aplicar los cambios de una pantalla a todas las demás")
            }

            controlRow(icon: "sun.max", value: reference.brightness, set: manager.setAllBrightness)
            controlRow(icon: "moon", value: reference.dimming, set: manager.setAllDimming)
            controlRow(icon: "thermometer.sun", value: reference.warmth, set: manager.setAllWarmth)

            HStack(spacing: 6) {
                Button {
                    manager.toggleAllBlackout()
                } label: {
                    Label(allBlackedOut ? "Encender" : "Negro",
                          systemImage: allBlackedOut ? "sun.max" : "rectangle.fill")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Button {
                    manager.resetAll()
                } label: {
                    Label("Restablecer", systemImage: "arrow.uturn.backward")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }

            Text(settings.syncBrightness
                 ? "Control unificado: mover una pantalla mueve todas."
                 : "Control individual: cada pantalla se ajusta por separado.")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.accentColor.opacity(0.09))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color.accentColor.opacity(0.18), lineWidth: 1)
        )
    }

    private func controlRow(icon: String,
                            value: Double,
                            set: @escaping (Double) -> Void) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(width: 14)

            Slider(
                value: Binding(
                    get: { min(1, max(0, value)) },
                    set: set
                ),
                in: 0...1
            )
            .controlSize(.small)

            Text("\(Int((min(1, max(0, value)) * 100).rounded()))%")
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 32, alignment: .trailing)
        }
    }
}

private struct MenuDisplayRow: View {
    @ObservedObject var display: DisplayState
    @EnvironmentObject private var manager: DisplayManager

    @State private var isRenaming = false
    @State private var renameText = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 8) {
                Image(systemName: display.isMain ? "display" : "display.2")
                    .foregroundStyle(display.isMain ? Color.accentColor : Color.secondary)
                    .frame(width: 18)

                VStack(alignment: .leading, spacing: 1) {
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        if isRenaming {
                            TextField("Nombre", text: $renameText)
                                .font(.subheadline.weight(.semibold))
                                .textFieldStyle(.roundedBorder)
                                .frame(width: 150)
                        } else {
                            Text(display.displayName)
                                .font(.subheadline.weight(.semibold))
                                .lineLimit(1)
                        }

                        if !isRenaming {
                            Button {
                                isRenaming = true
                                renameText = display.displayName
                            } label: {
                                Image(systemName: "pencil")
                                    .font(.caption)
                            }
                            .buttonStyle(.borderless)
                            .help("Renombrar pantalla")
                        }
                    }

                    if isRenaming {
                        HStack(spacing: 8) {
                            Button("Guardar") {
                                let trimmed = renameText.trimmingCharacters(in: .whitespacesAndNewlines)
                                if !trimmed.isEmpty { manager.renameDisplay(display, to: trimmed) }
                                isRenaming = false
                            }
                            Button("Cancelar") { isRenaming = false }
                            Spacer()
                        }
                        .font(.caption)
                    }

                    Text(display.modeSummary)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer()

                Text("\(display.brightnessPercent)%")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)

                Menu {
                    Button("Renombrar pantalla…") {
                        isRenaming = true
                        renameText = display.displayName
                    }
                    Button("Pantalla principal") { manager.setAsMain(display) }
                        .disabled(display.isMain || display.isMirrored)
                        .help(display.isMirrored ? "Deja de duplicar esta pantalla antes de asignarla como principal" : "Asignar como pantalla principal")
                    Button("Duplicar en la principal") {
                        if let main = manager.displays.first(where: { $0.isMain && $0.id != display.id }) {
                            manager.mirror(display, to: main)
                        }
                    }
                    .disabled(display.isMain)
                    Divider()
                    Button("Negro") { manager.toggleBlackout(display) }
                    Button("Restablecer") { manager.reset(display) }
                    Divider()
                    Button("Abrir ajustes") { AppDelegate.shared?.showMainWindow() }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
            }

            HStack(spacing: 8) {
                Image(systemName: "sun.min")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Slider(
                    value: Binding(
                        get: { display.brightness },
                        set: { manager.setBrightness(display, $0) }
                    ),
                    in: 0...1
                )
                .controlSize(.small)

                Button {
                    manager.toggleDimming(display)
                } label: {
                    Image(systemName: display.dimming > 0.01 ? "moon.fill" : "moon")
                        .font(.caption)
                }
                .buttonStyle(.borderless)
                .help("Atenuar 50 %")
            }
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(display.isMain ? Color.accentColor.opacity(0.07) : Color.primary.opacity(0.035))
        )
    }
}
