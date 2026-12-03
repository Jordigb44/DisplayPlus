import AppKit
import Combine
import CoreGraphics
import Foundation

@MainActor
final class DisplayManager: ObservableObject {
    static let shared = DisplayManager()

    @Published private(set) var displays: [DisplayState] = []
    @Published private(set) var ddcServices: [DDCServiceInfo] = []
    @Published private(set) var isScanningDDC = false
    @Published private(set) var isApplyingPreset = false
    @Published var globalError: String?
    @Published var lastRefresh = Date()

    private let engine = DDCEngine()
    private let settings = AppSettings.shared
    private var cancellables = Set<AnyCancellable>()
    private var refreshWork: DispatchWorkItem?
    private var scanGeneration = 0
    private var isRebuilding = false

    private init() {
        engine.onWriteFailure = { [weak self] displayID, code in
            self?.handleWriteFailure(displayID: displayID, code: code)
        }

        observeSystemEvents()
        observeSettings()
        rebuildStates()

        if settings.ddcEnabled {
            scanDDC()
        } else {
            disableDDC()
        }
    }

    // MARK: - Observation

    private func observeSystemEvents() {
        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.scheduleRefresh()
            }
        }

        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.scheduleRefresh()
            }
        }
    }

    private func observeSettings() {
        settings.$ddcEnabled
            .dropFirst()
            .sink { [weak self] enabled in
                Task { @MainActor in
                    if enabled {
                        self?.scanDDC()
                    } else {
                        self?.disableDDC()
                    }
                }
            }
            .store(in: &cancellables)
    }

    private func scheduleRefresh() {
        refreshWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            Task { @MainActor in
                self?.refresh()
            }
        }
        refreshWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: work)
    }

    // MARK: - Display list

    /// Clave estable de pantalla. La comparten el gestor, las sesiones y el
    /// CLI para resolver nombres sin crear un `DisplayManager` completo.
    nonisolated static func displayKey(vendor: UInt32,
                                       model: UInt32,
                                       serial: UInt32,
                                       isBuiltIn: Bool,
                                       index: Int,
                                       seenKeys: inout Set<String>) -> String {
        var baseKey = "\(vendor)-\(model)-\(serial)-\(isBuiltIn ? "b" : "e")"
        if seenKeys.contains(baseKey) {
            baseKey += "-\(index)"
        }
        var uniqueKey = baseKey
        var suffix = 2
        while seenKeys.contains(uniqueKey) {
            uniqueKey = "\(baseKey)-\(suffix)"
            suffix += 1
        }
        seenKeys.insert(uniqueKey)
        return uniqueKey
    }

    func refresh() {
        rebuildStates()
        if settings.ddcEnabled {
            scanDDC()
        }
    }

    private func rebuildStates() {
        guard !isRebuilding else { return }
        isRebuilding = true
        defer { isRebuilding = false }

        var count: UInt32 = 0
        guard CGGetOnlineDisplayList(0, nil, &count) == .success else {
            globalError = "No se pudieron enumerar las pantallas."
            return
        }

        var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
        CGGetOnlineDisplayList(count, &ids, &count)

        var seenKeys = Set<String>()
        var newStates: [DisplayState] = []

        for (index, displayID) in ids.enumerated() {
            let isBuiltIn = CGDisplayIsBuiltin(displayID) != 0
            let screen = NSScreen.screen(for: displayID)
            let name = screen?.localizedName ?? "Pantalla \(index + 1)"
            let vendor = CGDisplayVendorNumber(displayID)
            let model = CGDisplayModelNumber(displayID)
            let serial = CGDisplaySerialNumber(displayID)

            let uniqueKey = Self.displayKey(
                vendor: vendor,
                model: model,
                serial: serial,
                isBuiltIn: isBuiltIn,
                index: index,
                seenKeys: &seenKeys
            )

            var modes = DisplayModes.all(for: displayID)
            let currentMode = DisplayModes.current(for: displayID)
            if let currentMode,
               !modes.contains(where: { $0.matches(currentMode) }) {
                let info = DisplayModes.info(for: currentMode)
                modes.insert(info, at: 0)
            }
            let currentID = currentMode.flatMap { current in
                modes.first(where: { $0.matches(current) })?.id
            }

            let state = DisplayState(
                id: displayID,
                key: uniqueKey,
                name: name,
                isBuiltIn: isBuiltIn,
                vendor: vendor,
                model: model,
                serial: serial,
                bounds: CGDisplayBounds(displayID),
                isMain: CGDisplayIsMain(displayID) != 0,
                isMirrored: CGDisplayIsInMirrorSet(displayID) != 0,
                modes: modes,
                currentModeID: currentID,
                ddcServiceID: settings.mapping(for: uniqueKey)
            )
            state.customName = settings.customName(forKey: uniqueKey)

            if let old = displays.first(where: { $0.key == uniqueKey }) {
                state.brightness = old.brightness
                state.brightnessKind = old.brightnessKind
                state.brightnessMax = old.brightnessMax
                state.contrast = old.contrast
                state.contrastSupported = old.contrastSupported
                state.contrastMax = old.contrastMax
                state.volume = old.volume
                state.volumeSupported = old.volumeSupported
                state.volumeMax = old.volumeMax
                state.input = old.input
                state.inputSupported = old.inputSupported
                state.dimming = old.dimming
                state.warmth = old.warmth
                state.blackout = old.blackout
                state.ddcAvailable = old.ddcAvailable
                state.ddcStatus = old.ddcStatus
                state.customName = old.customName
            } else if settings.restoreSoftwareOnLaunch,
                      let session = SessionStore.shared.session(for: uniqueKey) {
                state.dimming = session.dimming
                state.warmth = session.warmth
                state.blackout = session.blackout
                if state.brightnessKind == .software, let brightness = session.softwareBrightness {
                    state.brightness = brightness
                }
            }

            if isBuiltIn {
                if SystemBrightness.canChange(displayID),
                   let brightness = SystemBrightness.get(displayID) {
                    state.brightness = brightness
                    state.brightnessKind = .displayServices
                } else if state.brightnessKind == .ddc {
                    state.brightnessKind = .software
                }
                state.ddcAvailable = false
            } else if !settings.ddcEnabled {
                state.brightnessKind = .software
                state.ddcAvailable = false
                state.ddcStatus = "DDC desactivado"
            }

            newStates.append(state)
        }

        displays = newStates
        CLIController.writeDisplaysCache(newStates)
        lastRefresh = Date()
        applySoftware()
        GammaController.shared.refresh(with: newStates)
    }

    // MARK: - DDC

    func scanDDC() {
        guard settings.ddcEnabled else {
            disableDDC()
            return
        }

        scanGeneration += 1
        let generation = scanGeneration
        let requests = displays.map {
            DDCEngine.ProbeRequest(
                displayID: $0.id,
                displayName: $0.name,
                displaySerial: $0.serial,
                isBuiltIn: $0.isBuiltIn,
                serviceID: $0.ddcServiceID
            )
        }

        for display in displays where !display.isBuiltIn {
            display.ddcStatus = "Detectando DDC…"
        }
        isScanningDDC = true

        engine.scan(requests: requests) { [weak self] results, services in
            guard let self, self.scanGeneration == generation else { return }
            self.isScanningDDC = false
            self.ddcServices = services
            self.applyProbeResults(results)
        }
    }

    private func applyProbeResults(_ results: [CGDirectDisplayID: DDCEngine.ProbeResult]) {
        for display in displays where !display.isBuiltIn {
            guard let result = results[display.id] else {
                display.ddcAvailable = false
                display.ddcStatus = "Sin servicio DDC"
                if display.brightnessKind == .ddc {
                    display.brightnessKind = .software
                }
                continue
            }

            if result.deviceFound {
                display.ddcAvailable = true
                if let serviceID = result.serviceID {
                    display.ddcServiceID = serviceID
                }
                if let brightness = result.brightness {
                    display.brightnessKind = .ddc
                    display.brightnessMax = max(brightness.max, 1)
                    display.brightness = brightness.normalized
                    display.ddcStatus = "DDC operativo"
                } else {
                    // Some monitors accept writes but do not implement reads.
                    display.brightnessKind = .ddc
                    display.ddcStatus = result.note
                }

                if let contrast = result.contrast {
                    display.contrastSupported = true
                    display.contrastMax = max(contrast.max, 1)
                    display.contrast = contrast.normalized
                } else {
                    display.contrastSupported = false
                }

                if let volume = result.volume {
                    display.volumeSupported = true
                    display.volumeMax = max(volume.max, 1)
                    display.volume = volume.normalized
                } else {
                    display.volumeSupported = false
                }

                if let input = result.input {
                    display.inputSupported = true
                    display.input = input.current
                } else {
                    display.inputSupported = false
                }
            } else {
                display.ddcAvailable = false
                display.brightnessKind = .software
                display.contrastSupported = false
                display.volumeSupported = false
                display.inputSupported = false
                display.ddcStatus = result.note
            }
        }

        applySoftware()
        lastRefresh = Date()
    }

    private func disableDDC() {
        scanGeneration += 1
        isScanningDDC = false
        engine.clear()
        ddcServices = []

        for display in displays where !display.isBuiltIn {
            display.ddcAvailable = false
            display.brightnessKind = .software
            display.contrastSupported = false
            display.volumeSupported = false
            display.inputSupported = false
            display.ddcStatus = "DDC desactivado"
        }
        applySoftware()
    }

    private func handleWriteFailure(displayID: CGDirectDisplayID, code: UInt8) {
        guard let display = displays.first(where: { $0.id == displayID }) else { return }

        switch code {
        case 0x10:
            if display.brightnessKind == .ddc {
                display.brightnessKind = .software
                display.ddcStatus = "DDC no respondió; brillo por software"
                settings.lastDDCError = "La escritura DDC de brillo falló en \(display.displayName)."
                applySoftware()
                SessionStore.shared.update(from: display)
            }
        case 0x12:
            display.contrastSupported = false
            display.ddcStatus = "El contraste DDC no respondió"
        case 0x62:
            display.volumeSupported = false
            display.ddcStatus = "El volumen DDC no respondió"
        case 0x60:
            display.inputSupported = false
            display.ddcStatus = "El cambio de entrada DDC no respondió"
        default:
            display.ddcStatus = String(format: "VCP 0x%02X no respondió", code)
        }
    }

    func setDDCService(_ serviceID: UInt64?, for display: DisplayState) {
        settings.setMapping(serviceID, for: display.key)
        display.ddcServiceID = serviceID
        scanDDC()
    }

    func readVCP(_ display: DisplayState, code: UInt8) async -> DDCValue? {
        await withCheckedContinuation { continuation in
            engine.read(displayID: display.id, code: code) { value in
                continuation.resume(returning: value)
            }
        }
    }

    func writeVCP(_ display: DisplayState, code: UInt8, value: UInt16) {
        engine.write(displayID: display.id, code: code, value: value)
    }

    // MARK: - Controls

    /// Displays affected by a per-display control. When unified control is on,
    /// every monitor follows the same value.
    private func targets(for display: DisplayState) -> [DisplayState] {
        settings.syncBrightness ? displays : [display]
    }

    /// Asigna un nombre visible a una pantalla (persistente).
    func renameDisplay(_ display: DisplayState, to newName: String) {
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        display.customName = trimmed.isEmpty ? nil : trimmed
        AppSettings.shared.setCustomName(display.customName, forKey: display.key)
        CLIController.writeDisplaysCache(displays)
        if display.customName != nil {
            HotKeyHUD.shared.flash(caption: "\(display.displayName) renombrada", icon: "pencil")
        }
    }

    func setBrightness(_ display: DisplayState, _ value: Double) {
        for target in targets(for: display) {
            applyBrightness(target, value)
        }
    }

    /// Menu-bar master control: always applies to every online monitor.
    func setAllBrightness(_ value: Double) {
        for display in displays {
            applyBrightness(display, value)
        }
    }

    /// Ajusta el brillo de todas las pantallas de forma relativa.
    /// Con el control sincronizado activo todas parten del mismo valor;
    /// con el control independiente cada pantalla conserva su diferencia.
    func adjustAllBrightness(by delta: Double) {
        if settings.syncBrightness {
            let base = displays.first?.brightness ?? 1
            setAllBrightness(max(0, min(1, base + delta)))
        } else {
            for display in displays {
                applyBrightness(display, max(0, min(1, display.brightness + delta)))
            }
        }
    }

    private func applyBrightness(_ display: DisplayState, _ value: Double) {
        let clamped = min(1, max(0, value))
        display.brightness = clamped

        switch display.brightnessKind {
        case .ddc:
            let raw = UInt16((clamped * Double(display.brightnessMax)).rounded())
            engine.write(displayID: display.id, code: 0x10, value: raw)
        case .displayServices:
            if !SystemBrightness.set(display.id, value: clamped) {
                display.brightnessKind = .software
                display.ddcStatus = "Brillo del sistema no disponible; usando software"
            }
        case .software:
            break
        }

        applySoftware()
        SessionStore.shared.update(from: display)
    }

    func adjustBrightness(by delta: Double, display: DisplayState? = nil) {
        guard let target = display ?? displayUnderMouse() ?? displays.first else { return }
        setBrightness(target, target.brightness + delta)
        HotKeyHUD.shared.show(display: target)
    }

    func setContrast(_ display: DisplayState, _ value: Double) {
        let clamped = min(1, max(0, value))
        display.contrast = clamped
        guard display.contrastSupported else { return }
        let raw = UInt16((clamped * Double(display.contrastMax)).rounded())
        engine.write(displayID: display.id, code: 0x12, value: raw)
    }

    func setVolume(_ display: DisplayState, _ value: Double) {
        let clamped = min(1, max(0, value))
        display.volume = clamped
        guard display.volumeSupported else { return }
        let raw = UInt16((clamped * Double(display.volumeMax)).rounded())
        engine.write(displayID: display.id, code: 0x62, value: raw)
    }

    func setInput(_ display: DisplayState, _ input: UInt16) {
        display.input = input
        guard display.inputSupported else { return }
        engine.write(displayID: display.id, code: 0x60, value: input)
    }

    func setDimming(_ display: DisplayState, _ value: Double) {
        let clamped = min(0.95, max(0, value))
        for target in targets(for: display) {
            target.dimming = clamped
            SessionStore.shared.update(from: target)
        }
        applySoftware()
    }

    func setAllDimming(_ value: Double) {
        let clamped = min(0.95, max(0, value))
        for target in displays {
            target.dimming = clamped
            SessionStore.shared.update(from: target)
        }
        applySoftware()
    }

    func setWarmth(_ display: DisplayState, _ value: Double) {
        let clamped = min(1, max(0, value))
        for target in targets(for: display) {
            target.warmth = clamped
            GammaController.shared.setWarmth(clamped, for: target.id)
            SessionStore.shared.update(from: target)
        }
    }

    func setAllWarmth(_ value: Double) {
        let clamped = min(1, max(0, value))
        for target in displays {
            target.warmth = clamped
            GammaController.shared.setWarmth(clamped, for: target.id)
            SessionStore.shared.update(from: target)
        }
    }

    func setBlackout(_ display: DisplayState, _ enabled: Bool) {
        for target in targets(for: display) {
            target.blackout = enabled
            SessionStore.shared.update(from: target)
        }
        applySoftware()
    }

    func setAllBlackout(_ enabled: Bool) {
        for target in displays {
            target.blackout = enabled
            SessionStore.shared.update(from: target)
        }
        applySoftware()
    }

    func toggleBlackout(_ display: DisplayState) {
        setBlackout(display, !display.blackout)
    }

    func toggleAllBlackout() {
        let allBlack = !displays.isEmpty && displays.allSatisfy(\.blackout)
        setAllBlackout(!allBlack)
    }

    func toggleDimming(_ display: DisplayState) {
        setDimming(display, display.dimming > 0.01 ? 0 : 0.5)
    }

    func reset(_ display: DisplayState) {
        reset(targets: targets(for: display))
    }

    func resetAll() {
        reset(targets: displays)
    }

    private func reset(targets: [DisplayState]) {
        for target in targets {
            applyBrightness(target, 1)
            target.dimming = 0
            target.warmth = 0
            target.blackout = false
            GammaController.shared.setWarmth(0, for: target.id)
            if target.contrastSupported { setContrast(target, 0.5) }
            if target.volumeSupported { setVolume(target, 0.5) }
            SessionStore.shared.update(from: target)
        }
        applySoftware()
    }

    private func applySoftware() {
        DimController.shared.sync(with: displays)
    }

    // MARK: - Modes and arrangement

    func setMode(_ mode: DisplayModeInfo, for display: DisplayState) {
        display.isBusy = true
        do {
            try DisplayModes.set(mode.mode, for: display.id)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) { [weak self, weak display] in
                guard let self, let display else { return }
                self.refreshStateAfterConfiguration(display)
            }
        } catch {
            display.isBusy = false
            globalError = error.localizedDescription
        }
    }

    private func refreshStateAfterConfiguration(_ display: DisplayState) {
        guard displays.contains(where: { $0 === display }) else { return }
        display.modes = DisplayModes.all(for: display.id)
        if let current = DisplayModes.current(for: display.id) {
            if !display.modes.contains(where: { $0.matches(current) }) {
                display.modes.insert(DisplayModes.info(for: current), at: 0)
            }
            display.currentModeID = display.modes.first(where: { $0.matches(current) })?.id
        }
        display.bounds = CGDisplayBounds(display.id)
        display.isMain = CGDisplayIsMain(display.id) != 0
        display.isMirrored = CGDisplayIsInMirrorSet(display.id) != 0
        display.isBusy = false
        DimController.shared.rebuildFrames()
        GammaController.shared.refresh(with: displays)
        lastRefresh = Date()
    }

    func setAsMain(_ display: DisplayState) {
        let target = CGDisplayBounds(display.id)
        var count: UInt32 = 0
        CGGetOnlineDisplayList(0, nil, &count)
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
        CGGetOnlineDisplayList(count, &ids, &count)

        var configuration: CGDisplayConfigRef?
        let begin = CGBeginDisplayConfiguration(&configuration)
        guard begin == .success, let configuration else {
            globalError = "No se pudo iniciar la configuración de pantallas (error \(begin.rawValue))."
            return
        }

        for id in ids {
            let bounds = CGDisplayBounds(id)
            let x = Int32((bounds.origin.x - target.origin.x).rounded())
            let y = Int32((bounds.origin.y - target.origin.y).rounded())
            CGConfigureDisplayOrigin(configuration, id, x, y)
        }

        let complete = CGCompleteDisplayConfiguration(configuration, .permanently)
        if complete != .success {
            globalError = "macOS rechazó el cambio de pantalla principal (error \(complete.rawValue))."
        } else {
            scheduleRefresh()
        }
    }

    func mirror(_ display: DisplayState, to master: DisplayState?) {
        var configuration: CGDisplayConfigRef?
        let begin = CGBeginDisplayConfiguration(&configuration)
        guard begin == .success, let configuration else {
            globalError = "No se pudo iniciar la configuración de pantallas."
            return
        }

        let masterID = master?.id ?? kCGNullDirectDisplay
        let result = CGConfigureDisplayMirrorOfDisplay(configuration, display.id, masterID)
        guard result == .success else {
            CGCancelDisplayConfiguration(configuration)
            globalError = "No se pudo cambiar la duplicación de pantalla (error \(result.rawValue))."
            return
        }

        let complete = CGCompleteDisplayConfiguration(configuration, .permanently)
        if complete != .success {
            globalError = "macOS rechazó la duplicación de pantalla (error \(complete.rawValue))."
        } else {
            scheduleRefresh()
        }
    }

    func unmirror(_ display: DisplayState) {
        mirror(display, to: nil)
    }

    // MARK: - Presets

    func savePreset(named name: String) {
        PresetStore.shared.addPreset(named: name, from: displays)
    }

    func apply(_ preset: DisplayPreset) {
        guard !displays.isEmpty else { return }
        isApplyingPreset = true
        defer { isApplyingPreset = false }

        for entry in preset.entries {
            guard let display = displays.first(where: { $0.key == entry.displayKey })
                    ?? displays.first(where: { $0.name == entry.name }) else {
                continue
            }

            if let mode = entry.mode,
               let match = display.modes.first(where: { $0.matches(mode) }) {
                setMode(match, for: display)
            }

            applyBrightness(display, entry.brightness)
            display.dimming = entry.dimming
            display.warmth = entry.warmth
            GammaController.shared.setWarmth(entry.warmth, for: display.id)
            display.blackout = entry.blackout

            display.contrast = entry.contrast
            if display.ddcAvailable {
                let raw = UInt16((entry.contrast * Double(max(display.contrastMax, 1))).rounded())
                engine.write(displayID: display.id, code: 0x12, value: raw)
            }

            display.volume = entry.volume
            if display.ddcAvailable {
                let raw = UInt16((entry.volume * Double(max(display.volumeMax, 1))).rounded())
                engine.write(displayID: display.id, code: 0x62, value: raw)
            }

            if let input = entry.input {
                display.input = input
                if display.ddcAvailable {
                    engine.write(displayID: display.id, code: 0x60, value: input)
                }
            }

            SessionStore.shared.update(from: display)
        }

        applySoftware()
        GammaController.shared.refresh(with: displays)
    }

    // MARK: - Quick actions

    func displayUnderMouse() -> DisplayState? {
        let point = NSEvent.mouseLocation
        if let screen = NSScreen.screens.first(where: { $0.frame.contains(point) }),
           let id = screen.displayID,
           let display = displays.first(where: { $0.id == id }) {
            return display
        }
        return displays.first(where: { $0.isMain }) ?? displays.first
    }

    func sleepDisplays() {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
        process.arguments = ["displaysleepnow"]
        try? process.run()
    }

    func openDisplaysPreferences() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.Displays-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
    }

    // MARK: - Diagnostics

    func diagnosticsText() -> String {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "dev"
        var lines: [String] = []
        lines.append("Display+ \(version)")
        lines.append(ProcessInfo.processInfo.operatingSystemVersionString)
        lines.append("Pantallas en línea: \(displays.count)")
        lines.append("")
        for display in displays {
            lines.append("• \(display.displayName)")
            lines.append("  \(display.diagnosticLine)")
            lines.append("  bounds=\(display.bounds)")
            lines.append("  modos=\(display.modes.count) (HiDPI: \(display.modes.filter { $0.isHiDPI }.count))")
            lines.append("  DisplayServices puede cambiar brillo: \(SystemBrightness.canChange(display.id))")
        }
        lines.append("")
        lines.append("Servicios DDC encontrados: \(ddcServices.count)")
        for service in ddcServices {
            lines.append("• [\(service.id)] \(service.displayName) · \(service.detail)")
            if !service.path.isEmpty { lines.append("  \(service.path)") }
        }
        lines.append("")

        let customShortcuts = HotKeyManager.Action.allCases.filter { settings.isCustomized($0) }
        lines.append("Atajos globales: \(settings.hotkeysEnabled ? "activados" : "desactivados")")
        lines.append("Atajos personalizados: \(customShortcuts.count)")
        for action in customShortcuts {
            lines.append("• \(action.title): \(settings.combo(for: action).displayString)")
        }
        lines.append("")
        lines.append("Fin del diagnóstico.")
        return lines.joined(separator: "\n")
    }
}
