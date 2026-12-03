import AppKit
import SwiftUI

struct MainWindowView: View {
    @EnvironmentObject private var manager: DisplayManager
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var presets: PresetStore

    @State private var selection: CGDirectDisplayID?
    @State private var presetName = ""

    private var selectedDisplay: DisplayState? {
        manager.displays.first { $0.id == selection } ?? manager.displays.first
    }

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Divider()
            detail
        }
        .frame(minWidth: 800, minHeight: 560)
        .onAppear {
            if selection == nil {
                selection = manager.displays.first(where: { $0.isMain })?.id
                    ?? manager.displays.first?.id
            }
        }
        .onChange(of: manager.displays.map(\.id)) { _, ids in
            if let selection, ids.contains(selection) { return }
            selection = manager.displays.first(where: { $0.isMain })?.id ?? ids.first
        }
        .alert("Display+", isPresented: Binding(
            get: { manager.globalError != nil },
            set: { if !$0 { manager.globalError = nil } }
        )) {
            Button("OK", role: .cancel) { manager.globalError = nil }
        } message: {
            Text(manager.globalError ?? "")
        }
    }

    // MARK: - Sidebar

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "display.2")
                    .foregroundStyle(.tint)
                Text("Pantallas")
                    .font(.headline)
                Spacer()
                if manager.isScanningDDC {
                    ProgressView().controlSize(.small)
                }
                Button {
                    manager.refresh()
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .buttonStyle(.borderless)
                .help("Actualizar pantallas")
            }
            .padding(14)

            Divider()

            ScrollView {
                VStack(spacing: 6) {
                    ForEach(manager.displays) { display in
                        DisplaySidebarRow(
                            display: display,
                            isSelected: display.id == selectedDisplay?.id
                        )
                        .onTapGesture { selection = display.id }
                    }
                }
                .padding(10)
            }

            Divider()

            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "slider.horizontal.3")
                        .foregroundStyle(.secondary)
                    Text("Presets")
                        .font(.subheadline.weight(.semibold))
                    Spacer()
                }

                HStack(spacing: 6) {
                    TextField("Nombre del preset", text: $presetName)
                        .textFieldStyle(.roundedBorder)
                        .controlSize(.small)
                    Button {
                        manager.savePreset(named: presetName)
                        presetName = ""
                    } label: {
                        Image(systemName: "plus")
                    }
                    .controlSize(.small)
                    .help("Guardar la configuración actual como preset")
                }

                if presets.presets.isEmpty {
                    Text("Aún no hay presets guardados.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(presets.presets) { preset in
                        HStack(spacing: 6) {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(preset.name)
                                    .font(.caption.weight(.medium))
                                Text("\(preset.entries.count) pantalla(s)")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button {
                                manager.apply(preset)
                            } label: {
                                Image(systemName: "play.circle")
                            }
                            .buttonStyle(.borderless)
                            .help("Aplicar preset")
                            Button {
                                presets.delete(preset)
                            } label: {
                                Image(systemName: "trash")
                            }
                            .buttonStyle(.borderless)
                            .help("Eliminar preset")
                        }
                        .padding(.vertical, 2)
                    }
                }

                Divider()

                Button {
                    AppDelegate.shared?.showSettingsWindow()
                } label: {
                    Label("Ajustes", systemImage: "gearshape")
                }
                .buttonStyle(.borderless)
                .font(.caption)
            }
            .padding(12)
        }
        .frame(width: 260)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    // MARK: - Detail

    @ViewBuilder
    private var detail: some View {
        if let display = selectedDisplay {
            DisplayDetailView(display: display)
                .environmentObject(manager)
                .environmentObject(settings)
                .environmentObject(presets)
                .id(display.id)
        } else {
            VStack(spacing: 10) {
                Image(systemName: "display.slash")
                    .font(.largeTitle)
                    .foregroundStyle(.secondary)
                Text("No se detectaron pantallas")
                    .font(.headline)
                Text("Conecta un monitor y pulsa Actualizar.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

// MARK: - Sidebar row

private struct DisplaySidebarRow: View {
    @ObservedObject var display: DisplayState
    let isSelected: Bool

    @State private var isRenaming = false
    @State private var renameText = ""

    var body: some View {
        HStack(spacing: 10) {
            DisplayThumbnail(isMain: display.isMain, isMirrored: display.isMirrored)

            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    if isRenaming {
                        TextField("Nombre", text: $renameText)
                            .font(.subheadline.weight(.medium))
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 140)
                    } else {
                        Text(display.displayName)
                            .font(.subheadline.weight(.medium))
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
                            if !trimmed.isEmpty { DisplayManager.shared.renameDisplay(display, to: trimmed) }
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
                HStack(spacing: 4) {
                    if display.isMain {
                        Badge(text: "Principal", color: .accentColor)
                    }
                    if display.isMirrored {
                        Badge(text: "Espejo", color: .orange)
                    }
                    Badge(text: display.ddcBadgeText, color: display.ddcAvailable ? .green : .secondary)
                }
            }

            Spacer(minLength: 0)
        }
        .padding(8)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(isSelected ? Color.accentColor.opacity(0.14) : Color.clear)
        )
        .contentShape(Rectangle())
    }
}

// MARK: - Detail body

private struct DisplayDetailView: View {
    @ObservedObject var display: DisplayState
    @EnvironmentObject private var manager: DisplayManager
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var presets: PresetStore

    @State private var pendingModeID: String?
    @State private var pendingInput: UInt16?
    @State private var renameAlertPresented = false
    @State private var renameText = ""

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                header
                modeCard
                brightnessCard
                softwareCard
                arrangementCard
                ddcCard
            }
            .padding(18)
        }
        .background(Color(nsColor: .underPageBackgroundColor))
        .alert(
            "Renombrar pantalla",
            isPresented: $renameAlertPresented
        ) {
            TextField("Nombre de la pantalla", text: $renameText)
                .textFieldStyle(.roundedBorder)

            Button("Guardar") {
                let trimmed = renameText.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty {
                    manager.renameDisplay(display, to: trimmed)
                }
            }
            Button("Cancelar", role: .cancel) {}

            Text("El nombre personalizado se usará en Display+, el menú de la barra y los ajustes.")
                .font(.caption)
                .foregroundStyle(.secondary)
        } message: {
            Text("Deja el nombre vacío y guarda para volver al nombre detectado por macOS.")
        }
        .onAppear {
            pendingModeID = display.currentModeID
            pendingInput = display.input
        }
        .onChange(of: display.currentModeID) { _, value in
            pendingModeID = value
        }
        .onChange(of: display.input) { _, value in
            pendingInput = value
        }
    }

    private var header: some View {
        HStack(spacing: 14) {
            DisplayThumbnail(isMain: display.isMain, isMirrored: display.isMirrored)
                .scaleEffect(1.45)
                .frame(width: 92, height: 62)

            VStack(alignment: .leading, spacing: 4) {
                Text(display.displayName)
                    .font(.title2.weight(.semibold))
                Text("\(display.modeSummary) · \(display.pixelSummary)")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                HStack(spacing: 5) {
                    Badge(text: display.isBuiltIn ? "Integrada" : "Externa")
                    if display.isMain { Badge(text: "Principal", color: .accentColor) }
                    if display.isMirrored { Badge(text: "Duplicada", color: .orange) }
                    Badge(text: display.ddcBadgeText, color: display.ddcAvailable ? .green : .secondary)
                }
            }

            Spacer()

            VStack(alignment: .trailing, spacing: 6) {
                Text("\(display.brightnessPercent) %")
                    .font(.system(size: 30, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                Text("Brillo \(display.brightnessKind.label)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.bottom, 2)
    }

    private var modeCard: some View {
        Card {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Label("Resolución y frecuencia", systemImage: "rectangle.inset.filled")
                        .font(.headline)
                    Spacer()
                    if display.isBusy {
                        ProgressView().controlSize(.small)
                    }
                }

                Text("\(display.modes.count) modos disponibles · \(display.modes.filter(\.isHiDPI).count) en HiDPI")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                HStack(spacing: 10) {
                    Picker("Modo", selection: $pendingModeID) {
                        ForEach(display.modes) { mode in
                            Text(mode.displayLabel).tag(Optional(mode.id))
                        }
                    }
                    .labelsHidden()
                    .frame(maxWidth: 420)

                    Button("Aplicar") {
                        guard let id = pendingModeID,
                              let mode = display.modes.first(where: { $0.id == id }) else { return }
                        manager.setMode(mode, for: display)
                    }
                    .disabled(display.isBusy || pendingModeID == nil || pendingModeID == display.currentModeID)
                }
            }
        }
    }

    private var brightnessCard: some View {
        Card {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Label("Brillo y color del monitor", systemImage: "sun.max")
                        .font(.headline)
                    Spacer()
                    if display.ddcAvailable {
                        Badge(text: "Control DDC", color: .green)
                    }
                }

                SliderRow(
                    title: "Brillo",
                    icon: "sun.max.fill",
                    value: display.brightness,
                    valueText: "\(display.brightnessPercent) %",
                    caption: captionForBrightness
                ) { value in
                    manager.setBrightness(display, value)
                }

                if display.contrastSupported {
                    SliderRow(
                        title: "Contraste",
                        icon: "circle.lefthalf.filled",
                        value: display.contrast,
                        valueText: "\(Int((display.contrast * 100).rounded())) %"
                    ) { value in
                        manager.setContrast(display, value)
                    }
                }

                if display.volumeSupported {
                    SliderRow(
                        title: "Volumen del monitor",
                        icon: "speaker.wave.2",
                        value: display.volume,
                        valueText: "\(Int((display.volume * 100).rounded())) %"
                    ) { value in
                        manager.setVolume(display, value)
                    }
                }

                if display.inputSupported {
                    HStack {
                        Label("Entrada de vídeo", systemImage: "cable.connector")
                            .font(.subheadline.weight(.medium))
                        Spacer()
                        Picker("Entrada", selection: $pendingInput) {
                            Text("Automática").tag(Optional<UInt16>(nil))
                            ForEach(InputSource.allCases) { source in
                                Text(source.label).tag(Optional(source.rawValue))
                            }
                            if let value = pendingInput,
                               InputSource(rawValue: value) == nil {
                                Text(InputSource.label(for: value)).tag(Optional(value))
                            }
                        }
                        .labelsHidden()
                        .frame(width: 180)
                        .onChange(of: pendingInput) { _, value in
                            if let value { manager.setInput(display, value) }
                        }
                    }
                }

                HStack {
                    Button {
                        manager.refresh()
                    } label: {
                        Label("Volver a leer del monitor", systemImage: "arrow.triangle.2.circlepath")
                    }
                    .controlSize(.small)

                    Spacer()

                    Button {
                        manager.reset(display)
                    } label: {
                        Label("Restablecer", systemImage: "arrow.counterclockwise")
                    }
                    .controlSize(.small)

                    Button {
                        renameText = display.customName ?? display.name
                        renameAlertPresented = true
                    } label: {
                        Label("Renombrar pantalla…", systemImage: "pencil")
                    }
                    .controlSize(.small)
                }
            }
        }
    }

    private func presentRenameAlert() {
        renameText = display.customName ?? display.name
        renameAlertPresented = true
    }

    private var captionForBrightness: String {
        switch display.brightnessKind {
        case .ddc:
            return "Ajuste por DDC/CI: actúa en el monitor, funciona sin señal de vídeo."
        case .displayServices:
            return "Brillo gestionado por macOS (DisplayServices)."
        case .software:
            return "El monitor no expone brillo por hardware; se atenúa por software."
        }
    }

    private var softwareCard: some View {
        Card {
            VStack(alignment: .leading, spacing: 14) {
                Label("Atenuación y confort visual", systemImage: "moon.stars")
                    .font(.headline)

                SliderRow(
                    title: "Atenuar pantalla",
                    icon: "moon.fill",
                    value: display.dimming,
                    range: 0...0.95,
                    valueText: "\(Int((display.dimming * 100).rounded())) %"
                ) { value in
                    manager.setDimming(display, value)
                }

                SliderRow(
                    title: "Temperatura cálida",
                    icon: "thermometer.sun",
                    value: display.warmth,
                    valueText: "\(Int((display.warmth * 100).rounded())) %",
                    caption: "Filtro de luz azul aplicado mediante tablas gamma."
                ) { value in
                    manager.setWarmth(display, value)
                }

                Toggle(isOn: Binding(
                    get: { display.blackout },
                    set: { _ in manager.toggleBlackout(display) }
                )) {
                    Label("Apagar visualmente la pantalla", systemImage: "power")
                }
                .toggleStyle(.switch)
            }
        }
    }

    private var arrangementCard: some View {
        Card {
            VStack(alignment: .leading, spacing: 12) {
                Label("Organización", systemImage: "rectangle.3.group")
                    .font(.headline)

                HStack(spacing: 10) {
                    Button {
                        manager.setAsMain(display)
                    } label: {
                        Label("Hacer principal", systemImage: "star")
                    }
                    .disabled(display.isMain || display.isMirrored)
                    .help(display.isMirrored ? "Deja de duplicar esta pantalla antes de asignarla como principal" : "Mueve \(display.displayName) al origen (0,0) y la convierte en la pantalla principal")

                    if display.isMirrored {
                        Button {
                            manager.unmirror(display)
                        } label: {
                            Label("Dejar de duplicar", systemImage: "rectangle.on.rectangle.slash")
                        }
                    } else {
                        Button {
                            if let main = manager.displays.first(where: { $0.isMain && $0.id != display.id }) {
                                manager.mirror(display, to: main)
                            }
                        } label: {
                            Label("Duplicar en la principal", systemImage: "rectangle.on.rectangle")
                        }
                        .disabled(display.isMain || manager.displays.count < 2)
                    }

                    Spacer()

                    Button {
                        manager.openDisplaysPreferences()
                    } label: {
                        Label("Ajustes de macOS…", systemImage: "gearshape")
                    }
                }
                .controlSize(.small)
            }
        }
    }

    private var ddcCard: some View {
        Card {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Label("DDC/CI", systemImage: "cable.connector")
                        .font(.headline)
                    Spacer()
                    Badge(
                        text: display.ddcAvailable ? "Disponible" : "No disponible",
                        color: display.ddcAvailable ? .green : .secondary
                    )
                }

                if let status = display.ddcStatus {
                    Text(status)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                HStack {
                    Text("Servicio asignado")
                        .font(.subheadline)
                    Spacer()
                    Picker("Servicio", selection: Binding(
                        get: { display.ddcServiceID },
                        set: { manager.setDDCService($0, for: display) }
                    )) {
                        Text("Automático").tag(Optional<UInt64>(nil))
                        ForEach(manager.ddcServices) { service in
                            Text(service.displayName).tag(Optional(service.id))
                        }
                    }
                    .labelsHidden()
                    .frame(width: 220)
                    .disabled(manager.ddcServices.isEmpty)
                }

                if manager.ddcServices.isEmpty {
                    Text("No se encontraron servicios DDC en el sistema. En pantallas externas antiguas o en configuraciones con adaptadores puede no haber DDC disponible.")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }
}

private extension DisplayModeInfo {
    var displayLabel: String {
        var parts = ["\(width) × \(height)"]
        if isHiDPI {
            parts.append("HiDPI")
        } else if pixelWidth != width || pixelHeight != height {
            parts.append("\(pixelWidth)×\(pixelHeight) px")
        }
        if refreshRate > 0 {
            parts.append(String(format: "%.0f Hz", refreshRate))
        }
        return parts.joined(separator: " · ")
    }
}
