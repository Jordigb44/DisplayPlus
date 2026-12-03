import AppKit
import SwiftUI

private struct PresetRow: View {
    let preset: DisplayPreset
    @EnvironmentObject private var manager: DisplayManager
    @EnvironmentObject private var presets: PresetStore

    @State private var draftName: String
    @State private var isEditing = false
    @FocusState private var isFocused: Bool

    init(preset: DisplayPreset) {
        self.preset = preset
        _draftName = State(initialValue: preset.name)
    }

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                TextField("Nombre", text: $draftName)
                    .textFieldStyle(.plain)
                    .font(.subheadline.weight(.medium))
                    .focused($isFocused)
                    .onSubmit(commit)
                    .onChange(of: isFocused) { _, focused in
                        if !focused { commit() }
                    }
                Text("\(preset.entries.count) pantalla(s)")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button {
                manager.apply(preset)
            } label: {
                Label("Aplicar", systemImage: "play.fill")
            }
            .controlSize(.small)
            Button(role: .destructive) {
                presets.delete(preset)
            } label: {
                Image(systemName: "trash")
            }
            .buttonStyle(.borderless)
        }
        .padding(.vertical, 3)
        .onChange(of: preset.name) { _, newName in
            if !isFocused { draftName = newName }
        }
    }

    private func commit() {
        let trimmed = draftName.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            draftName = preset.name
        } else if trimmed != preset.name {
            presets.rename(preset, to: trimmed)
        }
    }
}

struct SettingsView: View {
    @EnvironmentObject private var manager: DisplayManager
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var presets: PresetStore

    @State private var diagnostics = ""
    @State private var importError: String?
    @State private var editingAction: HotKeyManager.Action?
    @ObservedObject private var autoUpdater = AutoUpdater.shared

    var body: some View {
        TabView {
            generalTab
                .tabItem { Label("General", systemImage: "gearshape") }
            ddcTab
                .tabItem { Label("DDC/CI", systemImage: "cable.connector") }
            shortcutsTab
                .tabItem { Label("Atajos", systemImage: "keyboard") }
            presetsTab
                .tabItem { Label("Presets", systemImage: "slider.horizontal.3") }
            diagnosticsTab
                .tabItem { Label("Diagnóstico", systemImage: "stethoscope") }
            updatesTab
                .tabItem { Label("Actualizaciones", systemImage: "arrow.down.circle") }
        }
        .padding(18)
        .frame(minWidth: 580, minHeight: 480)
        .onAppear {
            diagnostics = manager.diagnosticsText()
        }
        .sheet(item: $editingAction) { action in
            HotKeyRecorderSheet(
                action: action,
                currentCombo: settings.combo(for: action),
                validate: { combo in
                    if let owner = HotKeyManager.Action.allCases.first(where: {
                        $0 != action && settings.combo(for: $0).matches(combo)
                    }) {
                        return "Ese atajo ya está asignado a “\(owner.title)”."
                    }
                    return nil
                },
                onSave: { combo in
                    settings.setCombo(combo, for: action)
                },
                onReset: {
                    settings.resetCombo(for: action)
                }
            )
        }
        .alert("No se pudo importar", isPresented: Binding(
            get: { importError != nil },
            set: { if !$0 { importError = nil } }
        )) {
            Button("OK", role: .cancel) { importError = nil }
        } message: {
            Text(importError ?? "")
        }
    }

    // MARK: - Actualizaciones

    private var updatesTab: some View {
        VStack(alignment: .leading, spacing: 16) {
            Section {
                Toggle("Buscar actualizaciones automáticamente", isOn: $settings.autoUpdateEnabled)
                    .font(.headline)
                Text("Cuando está activado, Display+ comprobará si hay una versión nueva en GitHub y te avisará para instalarla.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Divider()

            Section {
                Button {
                    Task {
                        await AutoUpdater.shared.checkForUpdates()
                    }
                } label: {
                    HStack {
                        if autoUpdater.isChecking {
                            ProgressView()
                                .controlSize(.small)
                        }
                        Image(systemName: "arrow.down.circle")
                        Text(autoUpdater.isChecking ? "Buscando…" : "Buscar actualizaciones ahora")
                    }
                }
                .disabled(autoUpdater.isChecking)

                if autoUpdater.updateAvailable, let latest = autoUpdater.latestVersion {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Versión \(latest) disponible")
                            .font(.headline)
                        if let notes = autoUpdater.releaseNotes, !notes.isEmpty {
                            Text(notes)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(3)
                        }
                        Button {
                            AutoUpdater.shared.installUpdate()
                        } label: {
                            HStack {
                                if autoUpdater.isDownloading {
                                    ProgressView()
                                        .controlSize(.small)
                                }
                                Text(autoUpdater.isDownloading ? "Instalando…" : "Instalar actualización")
                            }
                            .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(autoUpdater.isDownloading)

                        if autoUpdater.isDownloading {
                            ProgressView(value: autoUpdater.downloadProgress)
                                .frame(maxWidth: .infinity)
                            Text("\(Int(autoUpdater.downloadProgress * 100))%")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }

                        if !autoUpdater.statusMessage.isEmpty {
                            Text(autoUpdater.statusMessage)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                } else if !autoUpdater.updateAvailable && !autoUpdater.isChecking {
                    Text("No hay actualizaciones disponibles. Tienes la versión \(AutoUpdater.shared.currentTag).")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    // MARK: - General

    private var generalTab: some View {
        Form {
            Section("Inicio") {
                Toggle("Abrir Display+ al iniciar sesión", isOn: $settings.launchAtLogin)
                if let error = settings.launchError {
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(.red)
                }
                Toggle("Mostrar la ventana principal al abrir la app", isOn: $settings.showMainWindowAtLaunch)
            }

            Section("Barra de menús y Dock") {
                Toggle("Mostrar el porcentaje de brillo junto al icono", isOn: $settings.menuBarPercentage)
                Toggle("Mostrar Display+ en el Dock", isOn: $settings.showDockIcon)
                Text("Con el icono en el Dock puedes abrir y controlar la app desde el Dock o ⌘⇥, sin pasar por la barra de menús. El icono de la barra de menús sigue disponible.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Comportamiento") {
                Toggle("Activar control DDC/CI en monitores externos", isOn: $settings.ddcEnabled)
                Toggle("Controlar todos los monitores a la vez", isOn: $settings.syncBrightness)
                Text("Activo por defecto. Brillo, atenuación, temperatura y pantalla en negro se aplican a todas las pantallas desde la barra de menús o desde la ventana principal.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Toggle("Restaurar atenuación y temperatura al iniciar", isOn: $settings.restoreSoftwareOnLaunch)
                Toggle("Activar atajos de teclado globales", isOn: $settings.hotkeysEnabled)
            }

            Section("Acerca de") {
                HStack {
                    Image(systemName: "display.2")
                        .font(.title)
                        .foregroundStyle(.tint)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Display+")
                            .font(.headline)
                        Text("Utilidad de control de pantallas para macOS")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text("Versión \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "dev")")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .formStyle(.grouped)
    }

    // MARK: - DDC

    private var ddcTab: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Asigna manualmente cada pantalla a su servicio DDC si la detección automática falla. La asignación se guarda por pantalla (fabricante, modelo y número de serie).")
                .font(.callout)
                .foregroundStyle(.secondary)

            if manager.ddcServices.isEmpty {
                Card {
                    VStack(alignment: .leading, spacing: 6) {
                        Label("No hay servicios DDC disponibles", systemImage: "exclamationmark.triangle")
                            .font(.headline)
                        Text("macOS no ha expuesto servicios DCPAVServiceProxy para los monitores conectados. El brillo y el contraste se controlarán por software cuando sea posible.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            } else {
                List {
                    ForEach(manager.displays) { display in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(display.displayName)
                                    .font(.subheadline.weight(.medium))
                                Text("\(display.vendor)-\(display.model)-\(display.serial)")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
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
                        }
                        .padding(.vertical, 3)
                    }
                }
                .frame(minHeight: 220)

                Card {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Servicios detectados")
                            .font(.subheadline.weight(.semibold))
                        ForEach(manager.ddcServices) { service in
                            Text("[\(service.id)] \(service.displayName) · \(service.detail)")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .textSelection(.enabled)
                        }
                    }
                }
            }

            HStack {
                Button {
                    manager.refresh()
                } label: {
                    Label("Volver a detectar", systemImage: "arrow.clockwise")
                }
                .controlSize(.small)

                Spacer()

                if manager.isScanningDDC {
                    ProgressView().controlSize(.small)
                }
            }
        }
    }

    // MARK: - Shortcuts

    private var shortcutsTab: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("Los atajos actúan sobre la pantalla bajo el puntero del ratón. Si el control unificado está activo, también se aplican al resto de pantallas. Pulsa el lápiz para grabar una combinación nueva.")
                    .font(.callout)
                    .foregroundStyle(.secondary)

                ForEach(HotKeyManager.Group.allCases) { group in
                    shortcutGroupCard(group)
                }

                Toggle("Activar atajos globales", isOn: $settings.hotkeysEnabled)

                if !settings.hotkeysEnabled {
                    Text("Los atajos están desactivados. Actívalos para poder usarlos desde cualquier app.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                if let error = settings.lastHotKeyError {
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
            }
            .padding(.bottom, 8)
        }
    }

    private func shortcutGroupCard(_ group: HotKeyManager.Group) -> some View {
        Card {
            VStack(alignment: .leading, spacing: 10) {
                Text(group.rawValue)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)

                ForEach(HotKeyManager.Action.allCases.filter { $0.group == group }) { action in
                    shortcutEditorRow(action)
                }

                if group == .brightness {
                    Text("Mantén pulsado Subir o Bajar brillo para ajustarlo de forma continua sin repetir la combinación.")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }

                if group == .presets {
                    Text("Los atajos de preset aplican el preset correspondiente según el orden de la lista.")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private func shortcutEditorRow(_ action: HotKeyManager.Action) -> some View {
        let combo = settings.combo(for: action)

        return HStack(spacing: 8) {
            Text(actionTitle(action))
            Spacer()

            HStack(spacing: 4) {
                ForEach(combo.modifierSymbols, id: \.self) { symbol in
                    KeyCap(text: symbol)
                }
                KeyCap(text: combo.keyLabel)
            }

            Button {
                editingAction = action
            } label: {
                Image(systemName: "pencil")
            }
            .buttonStyle(.borderless)
            .help("Cambiar atajo")

            if settings.isCustomized(action) {
                Button {
                    settings.resetCombo(for: action)
                } label: {
                    Image(systemName: "arrow.counterclockwise")
                }
                .buttonStyle(.borderless)
                .help("Restablecer atajo predeterminado")
            }
        }
    }

    private func actionTitle(_ action: HotKeyManager.Action) -> String {
        if let index = action.presetIndex, index < presets.presets.count {
            return "Aplicar “\(presets.presets[index].name)”"
        }
        return action.title
    }

    // MARK: - Presets

    private var presetsTab: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Un preset guarda la resolución, el brillo, el contraste, el volumen, la entrada, la atenuación y la temperatura de cada pantalla conectada.")
                .font(.callout)
                .foregroundStyle(.secondary)

            List {
                ForEach(presets.presets) { preset in
                    PresetRow(preset: preset)
                        .environmentObject(manager)
                        .environmentObject(presets)
                }
            }
            .frame(minHeight: 220)

            if presets.presets.isEmpty {
                Text("Todavía no hay presets. Crea uno desde la ventana principal.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            HStack {
                Button {
                    manager.savePreset(named: "")
                } label: {
                    Label("Guardar estado actual", systemImage: "plus")
                }
                .controlSize(.small)

                Spacer()

                Button("Exportar…") { exportPresets() }
                    .controlSize(.small)
                Button("Importar…") { importPresets() }
                    .controlSize(.small)
            }
        }
    }

    private func exportPresets() {
        guard let data = presets.exportData() else { return }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "DisplayPlus-presets.json"
        panel.allowedContentTypes = [.json]
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return }
        try? data.write(to: url, options: .atomic)
    }

    private func importPresets() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url,
              let data = try? Data(contentsOf: url) else { return }
        do {
            try presets.importData(data)
        } catch {
            importError = error.localizedDescription
        }
    }

    // MARK: - Diagnostics

    private var diagnosticsTab: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Informe del sistema")
                    .font(.headline)
                Spacer()
                Button {
                    diagnostics = manager.diagnosticsText()
                } label: {
                    Label("Actualizar", systemImage: "arrow.clockwise")
                }
                .controlSize(.small)
                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(diagnostics, forType: .string)
                } label: {
                    Label("Copiar", systemImage: "doc.on.doc")
                }
                .controlSize(.small)
            }

            TextEditor(text: $diagnostics)
                .font(.system(.caption, design: .monospaced))
                .frame(minHeight: 320)
                .overlay(
                    RoundedRectangle(cornerRadius: 8)
                        .strokeBorder(Color.primary.opacity(0.12))
                )

            Text("Este informe no se envía a ningún sitio; solo se copia al portapapeles cuando lo pides.")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }
}
