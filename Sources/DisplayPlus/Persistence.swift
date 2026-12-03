import AppKit
import Combine
import Foundation
import ServiceManagement

extension NSScreen {
    var displayID: CGDirectDisplayID? {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
    }

    static func screen(for displayID: CGDirectDisplayID) -> NSScreen? {
        screens.first { $0.displayID == displayID }
    }
}

@MainActor
final class AppSettings: ObservableObject {
    static let shared = AppSettings()

    private enum Keys {
        static let launchAtLogin = "launchAtLogin"
        static let menuBarPercentage = "menuBarPercentage"
        static let ddcEnabled = "ddcEnabled"
        static let hotkeysEnabled = "hotkeysEnabled"
        static let restoreSoftwareOnLaunch = "restoreSoftwareOnLaunch"
        static let showMainWindowAtLaunch = "showMainWindowAtLaunch"
        static let showDockIcon = "showDockIcon"
        static let syncBrightness = "syncBrightness"
        static let hotKeyBindings = "hotKeyBindings"
        static let ddcMapping = "ddcServiceMapping"
        static let displayNames = "displayNames"
        static let autoUpdateEnabled = "autoUpdateEnabled"
    }

    private let defaults = UserDefaults.standard
    private var didLoad = false

    @Published var launchAtLogin: Bool {
        didSet {
            guard didLoad else { return }
            defaults.set(launchAtLogin, forKey: Keys.launchAtLogin)
            applyLaunchAtLogin()
        }
    }
    @Published var menuBarPercentage: Bool {
        didSet { guard didLoad else { return }; defaults.set(menuBarPercentage, forKey: Keys.menuBarPercentage) }
    }
    @Published var ddcEnabled: Bool {
        didSet { guard didLoad else { return }; defaults.set(ddcEnabled, forKey: Keys.ddcEnabled) }
    }
    @Published var hotkeysEnabled: Bool {
        didSet { guard didLoad else { return }; defaults.set(hotkeysEnabled, forKey: Keys.hotkeysEnabled) }
    }
    @Published var restoreSoftwareOnLaunch: Bool {
        didSet { guard didLoad else { return }; defaults.set(restoreSoftwareOnLaunch, forKey: Keys.restoreSoftwareOnLaunch) }
    }
    @Published var showMainWindowAtLaunch: Bool {
        didSet { guard didLoad else { return }; defaults.set(showMainWindowAtLaunch, forKey: Keys.showMainWindowAtLaunch) }
    }
    @Published var showDockIcon: Bool {
        didSet {
            guard didLoad else { return }
            defaults.set(showDockIcon, forKey: Keys.showDockIcon)
            applyActivationPolicy()
        }
    }
    @Published var syncBrightness: Bool {
        didSet { guard didLoad else { return }; defaults.set(syncBrightness, forKey: Keys.syncBrightness) }
    }
    @Published var hotKeyBindings: [String: HotKeyCombo] {
        didSet { guard didLoad else { return }; persistHotKeyBindings() }
    }
    @Published var ddcServiceMapping: [String: String] {
        didSet { guard didLoad else { return }; persistMapping() }
    }
    @Published var displayNames: [String: String] {
        didSet { guard didLoad else { return }; persistDisplayNames() }
    }
    @Published var autoUpdateEnabled: Bool {
        didSet { guard didLoad else { return }; defaults.set(autoUpdateEnabled, forKey: Keys.autoUpdateEnabled) }
    }
    @Published var launchError: String?
    @Published var lastDDCError: String?
    @Published var lastHotKeyError: String?

    private init() {
        defaults.register(defaults: [
            Keys.ddcEnabled: true,
            Keys.hotkeysEnabled: true,
            Keys.restoreSoftwareOnLaunch: true,
            Keys.menuBarPercentage: false,
            Keys.showMainWindowAtLaunch: false,
            Keys.showDockIcon: true,
            Keys.syncBrightness: true,
            Keys.autoUpdateEnabled: true
        ])

        launchAtLogin = SMAppService.mainApp.status == .enabled
        menuBarPercentage = defaults.bool(forKey: Keys.menuBarPercentage)
        ddcEnabled = defaults.bool(forKey: Keys.ddcEnabled)
        hotkeysEnabled = defaults.bool(forKey: Keys.hotkeysEnabled)
        restoreSoftwareOnLaunch = defaults.bool(forKey: Keys.restoreSoftwareOnLaunch)
        showMainWindowAtLaunch = defaults.bool(forKey: Keys.showMainWindowAtLaunch)
        showDockIcon = defaults.bool(forKey: Keys.showDockIcon)
        syncBrightness = defaults.bool(forKey: Keys.syncBrightness)
        autoUpdateEnabled = defaults.bool(forKey: Keys.autoUpdateEnabled)

        if let data = defaults.data(forKey: Keys.hotKeyBindings),
           let decoded = try? JSONDecoder().decode([String: HotKeyCombo].self, from: data) {
            hotKeyBindings = decoded
        } else {
            hotKeyBindings = [:]
        }

        if let data = defaults.data(forKey: Keys.ddcMapping),
           let decoded = try? JSONDecoder().decode([String: String].self, from: data) {
            ddcServiceMapping = decoded
        } else {
            ddcServiceMapping = [:]
        }

        if let data = defaults.data(forKey: Keys.displayNames),
           let decoded = try? JSONDecoder().decode([String: String].self, from: data) {
            displayNames = decoded
        } else {
            displayNames = [:]
        }

        didLoad = true
    }

    func mapping(for displayKey: String) -> UInt64? {
        guard let raw = ddcServiceMapping[displayKey] else { return nil }
        return UInt64(raw)
    }

    func customName(forKey displayKey: String) -> String? {
        displayNames[displayKey]
    }

    func setCustomName(_ name: String?, forKey displayKey: String) {
        if let name, !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            displayNames[displayKey] = name
        } else {
            displayNames.removeValue(forKey: displayKey)
        }
    }

    func setMapping(_ serviceID: UInt64?, for displayKey: String) {
        if let serviceID {
            ddcServiceMapping[displayKey] = String(serviceID)
        } else {
            ddcServiceMapping.removeValue(forKey: displayKey)
        }
    }

    func combo(for action: HotKeyManager.Action) -> HotKeyCombo {
        hotKeyBindings[action.storageKey] ?? action.defaultCombo
    }

    func isCustomized(_ action: HotKeyManager.Action) -> Bool {
        hotKeyBindings[action.storageKey] != nil
    }

    func setCombo(_ combo: HotKeyCombo?, for action: HotKeyManager.Action) {
        if let combo, !combo.matches(action.defaultCombo) {
            hotKeyBindings[action.storageKey] = combo
        } else {
            hotKeyBindings.removeValue(forKey: action.storageKey)
        }
    }

    func resetCombo(for action: HotKeyManager.Action) {
        setCombo(nil, for: action)
    }

    private func persistHotKeyBindings() {
        if let data = try? JSONEncoder().encode(hotKeyBindings) {
            defaults.set(data, forKey: Keys.hotKeyBindings)
        }
    }

    private func persistMapping() {
        if let data = try? JSONEncoder().encode(ddcServiceMapping) {
            defaults.set(data, forKey: Keys.ddcMapping)
        }
    }

    private func persistDisplayNames() {
        if let data = try? JSONEncoder().encode(displayNames) {
            defaults.set(data, forKey: Keys.displayNames)
        }
    }

    private func applyLaunchAtLogin() {
        do {
            if launchAtLogin {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            launchError = nil
        } catch {
            launchError = "No se pudo cambiar el inicio automático: \(error.localizedDescription)"
        }
    }

    private func applyActivationPolicy() {
        NSApp.setActivationPolicy(showDockIcon ? .regular : .accessory)
        if showDockIcon {
            NSApp.activate(ignoringOtherApps: false)
        }
    }
}

// MARK: - Session

final class SessionStore {
    static let shared = SessionStore()

    private let defaultsKey = "softwareSessions"
    private let defaults = UserDefaults.standard
    private var sessions: [String: SoftwareSession] = [:]
    private var saveWork: DispatchWorkItem?

    private init() {
        if let data = defaults.data(forKey: defaultsKey),
           let decoded = try? JSONDecoder().decode([String: SoftwareSession].self, from: data) {
            sessions = decoded
        }
    }

    func session(for displayKey: String) -> SoftwareSession? {
        sessions[displayKey]
    }

    func update(from display: DisplayState) {
        let softwareBrightness = display.brightnessKind == .software ? display.brightness : nil
        sessions[display.key] = SoftwareSession(
            dimming: display.dimming,
            warmth: display.warmth,
            blackout: display.blackout,
            softwareBrightness: softwareBrightness
        )
        schedulePersist()
    }

    func removeAll() {
        sessions.removeAll()
        defaults.removeObject(forKey: defaultsKey)
    }

    func flush() {
        saveWork?.cancel()
        saveWork = nil
        persist()
    }

    private func schedulePersist() {
        saveWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.persist()
        }
        saveWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: work)
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(sessions) {
            defaults.set(data, forKey: defaultsKey)
        }
    }
}

// MARK: - Presets

@MainActor
final class PresetStore: ObservableObject {
    static let shared = PresetStore()

    @Published private(set) var presets: [DisplayPreset] = []

    private let fileURL: URL

    private init() {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let directory = support.appendingPathComponent("Display+", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        fileURL = directory.appendingPathComponent("presets.json")
        load()
    }

    @discardableResult
    func addPreset(named name: String, from displays: [DisplayState]) -> DisplayPreset {
        let entries = displays.map { display in
            PresetEntry(
                displayKey: display.key,
                name: display.name,
                brightness: display.brightness,
                contrast: display.contrast,
                volume: display.volume,
                input: display.input,
                dimming: display.dimming,
                warmth: display.warmth,
                blackout: display.blackout,
                mode: display.currentMode.map {
                    PresetMode(
                        width: $0.width,
                        height: $0.height,
                        pixelWidth: $0.pixelWidth,
                        pixelHeight: $0.pixelHeight,
                        refreshRate: $0.refreshRate
                    )
                }
            )
        }

        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let preset = DisplayPreset(
            id: UUID(),
            name: trimmed.isEmpty ? "Preset \(presets.count + 1)" : trimmed,
            createdAt: Date(),
            entries: entries
        )
        presets.append(preset)
        save()
        return preset
    }

    func delete(_ preset: DisplayPreset) {
        presets.removeAll { $0.id == preset.id }
        save()
    }

    func rename(_ preset: DisplayPreset, to name: String) {
        guard let index = presets.firstIndex(where: { $0.id == preset.id }) else { return }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        presets[index].name = trimmed
        save()
    }

    func exportData() -> Data? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return try? encoder.encode(presets)
    }

    func importData(_ data: Data) throws {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let imported = try decoder.decode([DisplayPreset].self, from: data)
        for preset in imported {
            if let index = presets.firstIndex(where: { $0.id == preset.id }) {
                presets[index] = preset
            } else {
                presets.append(preset)
            }
        }
        save()
    }

    private func load() {
        guard let data = try? Data(contentsOf: fileURL) else { return }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        presets = (try? decoder.decode([DisplayPreset].self, from: data)) ?? []
    }

    private func save() {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(presets) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }
}
