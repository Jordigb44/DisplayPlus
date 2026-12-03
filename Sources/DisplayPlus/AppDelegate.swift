import AppKit
import Combine
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    static weak var shared: AppDelegate?

    private var mainWindow: NSWindow?
    private var settingsWindow: NSWindow?
    private var controlPanel: NSPanel?
    private var cliCheckTimer: Timer?
    private var cancellables = Set<AnyCancellable>()
    private var hotKeysSuspended = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        Self.shared = self
        NSApp.setActivationPolicy(AppSettings.shared.showDockIcon ? .regular : .accessory)
        buildMainMenu()
        StatusMenuController.shared.install()

        HotKeyManager.shared.onAction = { [weak self] action in
            Task { @MainActor in
                self?.handleHotKey(action)
            }
        }
        reloadHotKeys()

        AppSettings.shared.$hotkeysEnabled
            .dropFirst()
            .sink { [weak self] _ in
                self?.reloadHotKeys()
            }
            .store(in: &cancellables)

        AppSettings.shared.$hotKeyBindings
            .dropFirst()
            .sink { [weak self] _ in
                self?.reloadHotKeys()
            }
            .store(in: &cancellables)

        _ = DisplayManager.shared

        if CommandLine.arguments.contains("--diagnostics") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
                print(StatusMenuController.shared.diagnosticLine)
                print(DisplayManager.shared.diagnosticsText())
                NSApp.terminate(nil)
            }
            return
        }

        if CommandLine.arguments.contains("--dump-menu") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                print(StatusMenuController.shared.diagnosticMenuDump())
                NSApp.terminate(nil)
            }
            return
        }

        if CommandLine.arguments.contains("--show-menu") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
                StatusMenuController.shared.openAppMenuProgrammatically()
            }
        }

        if CommandLine.arguments.contains("--show-quick-menu") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
                StatusMenuController.shared.openQuickMenuProgrammatically()
            }
        }

        if CommandLine.arguments.contains("--show-panel") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in
                self?.showControlPanel()
            }
        }

        if CommandLine.arguments.contains("--identify") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
                DisplayIdentifier.shared.identify(DisplayManager.shared.displays)
            }
        }

        let shouldShowMainWindow = AppSettings.shared.showMainWindowAtLaunch
            || CommandLine.arguments.contains("--show-window")
            || (AppSettings.shared.showDockIcon && NSApp.isActive)
        if shouldShowMainWindow {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
                self?.showMainWindow()
            }
        }

        if AppSettings.shared.autoUpdateEnabled {
            DispatchQueue.main.asyncAfter(deadline: .now() + 3.0) {
                Task {
                    await AutoUpdater.shared.checkForUpdates()
                }
            }
        }

        // Timer para comprobar comandos CLI escritos en archivo (comunicación entre procesos)
        cliCheckTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { _ in
            Task {
                await self.checkCLICommandFile()
            }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        SessionStore.shared.flush()
        GammaController.shared.restoreAll()
        DimController.shared.tearDown()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showMainWindow()
        return true
    }

    // MARK: - Windows

    func showMainWindow() {
        if mainWindow == nil {
            let view = MainWindowView()
                .environmentObject(DisplayManager.shared)
                .environmentObject(AppSettings.shared)
                .environmentObject(PresetStore.shared)

            mainWindow = makeWindow(
                title: "Display+",
                size: NSSize(width: 980, height: 760),
                minSize: NSSize(width: 800, height: 560),
                content: view
            )
        }

        if let window = mainWindow {
            if window.isMiniaturized { window.deminiaturize(nil) }
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    func showSettingsWindow() {
        if settingsWindow == nil {
            let view = SettingsView()
                .environmentObject(DisplayManager.shared)
                .environmentObject(AppSettings.shared)
                .environmentObject(PresetStore.shared)

            settingsWindow = makeWindow(
                title: "Ajustes de Display+",
                size: NSSize(width: 660, height: 640),
                minSize: NSSize(width: 580, height: 480),
                content: view
            )
        }

        if let window = settingsWindow {
            if window.isMiniaturized { window.deminiaturize(nil) }
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    /// Floating copy of the compact control panel, kept as an optional extra
    /// to the native menu-bar dropdown.
    func showControlPanel() {
        if controlPanel == nil {
            let view = MenuBarView()
                .environmentObject(DisplayManager.shared)
                .environmentObject(AppSettings.shared)
                .environmentObject(PresetStore.shared)

            let hosting = NSHostingController(rootView: view)
            let panel = NSPanel(contentViewController: hosting)
            panel.title = "Panel de control de Display+"
            panel.styleMask = [.titled, .closable, .utilityWindow, .resizable]
            panel.isFloatingPanel = true
            panel.level = .floating
            panel.hidesOnDeactivate = false
            panel.isReleasedWhenClosed = false
            panel.setContentSize(NSSize(width: 380, height: 660))
            panel.center()
            controlPanel = panel
        }

        if let panel = controlPanel {
            if panel.isMiniaturized { panel.deminiaturize(nil) }
            panel.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    private func makeWindow<V: View>(title: String, size: NSSize, minSize: NSSize, content: V) -> NSWindow {
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = title
        window.minSize = minSize
        window.isReleasedWhenClosed = false
        window.center()
        window.contentView = NSHostingView(rootView: content)
        return window
    }

    // MARK: - Hotkeys

    func reloadHotKeys() {
        guard !hotKeysSuspended else { return }

        guard AppSettings.shared.hotkeysEnabled else {
            HotKeyManager.shared.uninstall()
            AppSettings.shared.lastHotKeyError = nil
            return
        }

        var bindings: [HotKeyManager.Action: HotKeyCombo] = [:]
        for action in HotKeyManager.Action.allCases {
            bindings[action] = AppSettings.shared.combo(for: action)
        }

        let errors = HotKeyManager.shared.install(bindings: bindings)
        AppSettings.shared.lastHotKeyError = errors.first
        if !errors.isEmpty {
            print("Display+: " + errors.joined(separator: " · "))
        }
    }

    func suspendHotKeys() {
        hotKeysSuspended = true
        HotKeyManager.shared.uninstall()
    }

    func resumeHotKeys() {
        hotKeysSuspended = false
        reloadHotKeys()
    }

    private func handleHotKey(_ action: HotKeyManager.Action) {
        if let index = action.presetIndex {
            applyPreset(at: index)
            return
        }

        let manager = DisplayManager.shared
        let display = manager.displayUnderMouse()

        switch action {
        case .brightnessUp:
            manager.adjustBrightness(by: 0.05, display: display)
        case .brightnessDown:
            manager.adjustBrightness(by: -0.05, display: display)
        case .resetBrightness:
            if let display {
                manager.setBrightness(display, 1)
                HotKeyHUD.shared.show(display: display, caption: "Brillo al 100 %")
            }
        case .warmthUp:
            if let display {
                manager.setWarmth(display, display.warmth + 0.1)
                HotKeyHUD.shared.show(
                    display: display,
                    caption: "Temperatura cálida",
                    value: display.warmth,
                    icon: "thermometer.sun.fill"
                )
            }
        case .warmthDown:
            if let display {
                manager.setWarmth(display, display.warmth - 0.1)
                HotKeyHUD.shared.show(
                    display: display,
                    caption: "Temperatura cálida",
                    value: display.warmth,
                    icon: "thermometer.sun.fill"
                )
            }
        case .toggleWarmth:
            if let display {
                let target = display.warmth > 0.01 ? 0 : 0.4
                manager.setWarmth(display, target)
                HotKeyHUD.shared.show(
                    display: display,
                    caption: target > 0 ? "Temperatura cálida" : "Temperatura neutra",
                    value: display.warmth,
                    icon: "thermometer.sun.fill"
                )
            }
        case .toggleDimming:
            if let display {
                manager.toggleDimming(display)
                HotKeyHUD.shared.show(
                    display: display,
                    caption: display.dimming > 0.01 ? "Atenuación 50 %" : "Atenuación desactivada",
                    value: display.dimming,
                    icon: "moon.fill"
                )
            }
        case .toggleBlackout:
            if let display {
                manager.toggleBlackout(display)
                HotKeyHUD.shared.show(
                    display: display,
                    caption: display.blackout ? "Pantalla en negro" : "Pantalla encendida",
                    value: display.blackout ? 1 : 0,
                    icon: display.blackout ? "rectangle.fill" : "sun.max.fill"
                )
            }
        case .resetDisplay:
            if let display {
                manager.reset(display)
                HotKeyHUD.shared.show(
                    display: display,
                    caption: "Pantalla restablecida",
                    value: display.brightness,
                    icon: "arrow.uturn.backward"
                )
            }
        case .toggleUnified:
            AppSettings.shared.syncBrightness.toggle()
            HotKeyHUD.shared.flash(
                caption: AppSettings.shared.syncBrightness
                    ? "Control unificado activado"
                    : "Control individual activado",
                icon: "display.2"
            )
        case .openWindow:
            showMainWindow()
        case .openSettings:
            showSettingsWindow()
        default:
            break
        }
    }

    private func applyPreset(at index: Int) {
        let presets = PresetStore.shared.presets
        guard index < presets.count else {
            HotKeyHUD.shared.flash(
                caption: "No hay preset \(index + 1) guardado",
                icon: "exclamationmark.triangle"
            )
            return
        }

        let preset = presets[index]
        DisplayManager.shared.apply(preset)
        HotKeyHUD.shared.flash(
            caption: "Preset aplicado: \(preset.name)",
            icon: "slider.horizontal.3"
        )
    }

    // MARK: - Menu

    private func buildMainMenu() {
        let mainMenu = NSMenu()

        let appItem = NSMenuItem()
        mainMenu.addItem(appItem)
        let appMenu = NSMenu()
        appItem.submenu = appMenu

        appMenu.addItem(
            withTitle: "Acerca de Display+",
            action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)),
            keyEquivalent: ""
        )
        appMenu.addItem(.separator())

        let prefs = NSMenuItem(title: "Ajustes…", action: #selector(showSettingsFromMenu), keyEquivalent: ",")
        prefs.target = self
        appMenu.addItem(prefs)

        let refresh = NSMenuItem(title: "Actualizar pantallas", action: #selector(refreshDisplays), keyEquivalent: "r")
        refresh.target = self
        appMenu.addItem(refresh)

        appMenu.addItem(.separator())
        appMenu.addItem(
            withTitle: "Ocultar Display+",
            action: #selector(NSApplication.hide(_:)),
            keyEquivalent: "h"
        )
        appMenu.addItem(.separator())
        appMenu.addItem(
            withTitle: "Salir de Display+",
            action: #selector(NSApplication.terminate(_:)),
            keyEquivalent: "q"
        )

        let editItem = NSMenuItem()
        mainMenu.addItem(editItem)
        let editMenu = NSMenu(title: "Edición")
        editItem.submenu = editMenu
        editMenu.addItem(withTitle: "Deshacer", action: NSSelectorFromString("undo:"), keyEquivalent: "z")
        editMenu.addItem(withTitle: "Rehacer", action: NSSelectorFromString("redo:"), keyEquivalent: "Z")
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "Cortar", action: NSSelectorFromString("cut:"), keyEquivalent: "x")
        editMenu.addItem(withTitle: "Copiar", action: NSSelectorFromString("copy:"), keyEquivalent: "c")
        editMenu.addItem(withTitle: "Pegar", action: NSSelectorFromString("paste:"), keyEquivalent: "v")
        editMenu.addItem(withTitle: "Seleccionar todo", action: NSSelectorFromString("selectAll:"), keyEquivalent: "a")

        let displaysItem = NSMenuItem()
        mainMenu.addItem(displaysItem)
        let displaysMenu = NSMenu(title: "Pantallas")
        displaysItem.submenu = displaysMenu

        let open = NSMenuItem(title: "Abrir ventana", action: #selector(showMainFromMenu), keyEquivalent: "0")
        open.target = self
        displaysMenu.addItem(open)

        let sleep = NSMenuItem(title: "Dormir pantallas", action: #selector(sleepDisplays), keyEquivalent: "")
        sleep.target = self
        displaysMenu.addItem(sleep)

        let prefs2 = NSMenuItem(title: "Preferencias de pantalla de macOS…", action: #selector(openDisplayPreferences), keyEquivalent: "")
        prefs2.target = self
        displaysMenu.addItem(prefs2)

        let windowItem = NSMenuItem()
        mainMenu.addItem(windowItem)
        let windowMenu = NSMenu(title: "Ventana")
        windowItem.submenu = windowMenu
        windowMenu.addItem(withTitle: "Minimizar", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        windowMenu.addItem(withTitle: "Zoom", action: #selector(NSWindow.performZoom(_:)), keyEquivalent: "")
        windowMenu.addItem(withTitle: "Cerrar", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")

        NSApp.mainMenu = mainMenu
        NSApp.windowsMenu = windowMenu
    }

    // MARK: - Dock menu

    func applicationDockMenu(_ sender: NSApplication) -> NSMenu? {
        let manager = DisplayManager.shared
        let display = manager.displayUnderMouse()
        let menu = NSMenu()

        let open = NSMenuItem(title: "Abrir Display+", action: #selector(showMainFromMenu), keyEquivalent: "")
        open.target = self
        menu.addItem(open)

        let settings = NSMenuItem(title: "Ajustes…", action: #selector(showSettingsFromMenu), keyEquivalent: "")
        settings.target = self
        menu.addItem(settings)

        let login = NSMenuItem(title: "Abrir al iniciar sesión", action: #selector(dockToggleLaunchAtLogin), keyEquivalent: "")
        login.target = self
        login.state = AppSettings.shared.launchAtLogin ? .on : .off
        menu.addItem(login)

        menu.addItem(.separator())

        let brighter = NSMenuItem(title: "Subir brillo", action: #selector(dockBrightnessUp), keyEquivalent: "")
        brighter.target = self
        menu.addItem(brighter)

        let darker = NSMenuItem(title: "Bajar brillo", action: #selector(dockBrightnessDown), keyEquivalent: "")
        darker.target = self
        menu.addItem(darker)

        let dimming = NSMenuItem(title: "Atenuar / restaurar", action: #selector(dockToggleDimming), keyEquivalent: "")
        dimming.target = self
        dimming.state = (display?.dimming ?? 0) > 0.01 ? .on : .off
        menu.addItem(dimming)

        let blackout = NSMenuItem(title: "Pantalla en negro", action: #selector(dockToggleBlackout), keyEquivalent: "")
        blackout.target = self
        blackout.state = display?.blackout == true ? .on : .off
        menu.addItem(blackout)

        let unified = NSMenuItem(title: "Control unificado", action: #selector(dockToggleUnified), keyEquivalent: "")
        unified.target = self
        unified.state = AppSettings.shared.syncBrightness ? .on : .off
        menu.addItem(unified)

        if manager.displays.count > 1 {
            menu.addItem(.separator())
            let mainItem = NSMenuItem(title: "Pantalla principal", action: nil, keyEquivalent: "")
            mainItem.image = NSImage(systemSymbolName: "star", accessibilityDescription: nil)
            let mainMenu = NSMenu(title: "Pantalla principal")
            for candidate in manager.displays {
                let item = NSMenuItem(
                    title: candidate.isMain ? "\(candidate.name) · Principal" : candidate.name,
                    action: #selector(dockSetAsMain(_:)),
                    keyEquivalent: ""
                )
                item.target = self
                item.representedObject = candidate
                item.state = candidate.isMain ? .on : .off
                item.isEnabled = !candidate.isMain && !candidate.isMirrored
                mainMenu.addItem(item)
            }
            mainItem.submenu = mainMenu
            menu.addItem(mainItem)
        }

        if !PresetStore.shared.presets.isEmpty {
            menu.addItem(.separator())
            let presetItem = NSMenuItem(title: "Presets", action: nil, keyEquivalent: "")
            let presetMenu = NSMenu(title: "Presets")
            for (index, preset) in PresetStore.shared.presets.enumerated() {
                let item = NSMenuItem(title: preset.name, action: #selector(dockApplyPreset(_:)), keyEquivalent: "")
                item.tag = index
                item.target = self
                presetMenu.addItem(item)
            }
            presetItem.submenu = presetMenu
            menu.addItem(presetItem)
        }

        menu.addItem(.separator())
        let sleep = NSMenuItem(title: "Dormir pantallas", action: #selector(sleepDisplays), keyEquivalent: "")
        sleep.target = self
        menu.addItem(sleep)

        return menu
    }

    @objc private func dockBrightnessUp() {
        DisplayManager.shared.adjustBrightness(by: 0.05)
    }

    @objc private func dockBrightnessDown() {
        DisplayManager.shared.adjustBrightness(by: -0.05)
    }

    @objc private func dockToggleDimming() {
        handleHotKey(.toggleDimming)
    }

    @objc private func dockToggleBlackout() {
        handleHotKey(.toggleBlackout)
    }

    @objc private func dockToggleUnified() {
        handleHotKey(.toggleUnified)
    }

    @objc private func dockSetAsMain(_ sender: NSMenuItem) {
        guard let display = sender.representedObject as? DisplayState else { return }
        DisplayManager.shared.setAsMain(display)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) {
            if display.isMain {
                HotKeyHUD.shared.flash(
                    caption: "\(display.displayName) es ahora la pantalla principal",
                    icon: "star.fill"
                )
            } else if let error = DisplayManager.shared.globalError {
                HotKeyHUD.shared.flash(caption: error, icon: "exclamationmark.triangle")
            }
        }
    }

    @objc private func dockToggleLaunchAtLogin() {
        AppSettings.shared.launchAtLogin.toggle()
        if let error = AppSettings.shared.launchError {
            HotKeyHUD.shared.flash(caption: error, icon: "exclamationmark.triangle")
        } else {
            HotKeyHUD.shared.flash(
                caption: AppSettings.shared.launchAtLogin
                    ? "Display+ se abrirá al iniciar sesión"
                    : "Inicio automático desactivado",
                icon: "power"
            )
        }
    }

    @objc private func dockApplyPreset(_ sender: NSMenuItem) {
        applyPreset(at: sender.tag)
    }

    @objc private func showSettingsFromMenu() {
        showSettingsWindow()
    }

    @objc private func showMainFromMenu() {
        showMainWindow()
    }

    @objc private func refreshDisplays() {
        DisplayManager.shared.refresh()
    }

    @objc private func sleepDisplays() {
        DisplayManager.shared.sleepDisplays()
    }

    @objc private func openDisplayPreferences() {
        DisplayManager.shared.openDisplaysPreferences()
    }

    // MARK: - CLI command handling (comunicación entre procesos)

    @MainActor
    private func checkCLICommandFile() {
        let fileURL = URL(fileURLWithPath: "/tmp/DisplayPlusCLICommand.json")
        guard FileManager.default.fileExists(atPath: fileURL.path),
              let data = try? Data(contentsOf: fileURL),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let command = json["command"] as? String else {
            return
        }
        try? FileManager.default.removeItem(at: fileURL)
        handleCLICommand(command, userInfo: json)
    }

    @MainActor
    private func handleCLICommand(_ command: String, userInfo: [String: Any]) {
        let manager = DisplayManager.shared

        func displayByID(_ id: Int) -> DisplayState? {
            manager.displays.first { $0.id == CGDirectDisplayID(id) }
        }

        switch command {
        case "set_brightness":
            if let id = userInfo["displayID"] as? Int,
               let value = userInfo["value"] as? Double,
               let display = displayByID(id) {
                manager.setBrightness(display, value)
            }
        case "set_all_brightness":
            if let value = userInfo["value"] as? Double {
                manager.setAllBrightness(value)
            }
        case "ajustar_brillo":
            if let id = userInfo["displayID"] as? Int,
               let delta = userInfo["delta"] as? Double,
               let display = displayByID(id) {
                manager.setBrightness(display, max(0, min(1, display.brightness + delta)))
            }
        case "ajustar_todo_el_brillo":
            if let delta = userInfo["delta"] as? Double,
               let reference = manager.displays.first {
                // Calcular el destino una sola vez: con brillo sincronizado,
                // aplicar pantalla por pantalla duplicaría el ajuste.
                let target = max(0, min(1, reference.brightness + delta))
                manager.setAllBrightness(target)
            }
        case "brillo_mas":
            if let id = userInfo["displayID"] as? Int,
               let display = displayByID(id) {
                manager.setBrightness(display, max(0, min(1, display.brightness + 0.05)))
            }
        case "brillo_menos":
            if let id = userInfo["displayID"] as? Int,
               let display = displayByID(id) {
                manager.setBrightness(display, max(0, min(1, display.brightness - 0.05)))
            }
        case "todo_el_brillo_mas":
            if let reference = manager.displays.first {
                let target = max(0, min(1, reference.brightness + 0.05))
                manager.setAllBrightness(target)
            }
        case "todo_el_brillo_menos":
            if let reference = manager.displays.first {
                let target = max(0, min(1, reference.brightness - 0.05))
                manager.setAllBrightness(target)
            }
        case "set_dimming":
            if let id = userInfo["displayID"] as? Int,
               let value = userInfo["value"] as? Double,
               let display = displayByID(id) {
                manager.setDimming(display, value)
            }
        case "set_all_dimming":
            if let value = userInfo["value"] as? Double {
                manager.setAllDimming(value)
            }
        case "toggle_blackout":
            if let id = userInfo["displayID"] as? Int,
               let display = displayByID(id) {
                manager.toggleBlackout(display)
            }
        case "set_all_blackout":
            if let enabled = userInfo["enabled"] as? Bool {
                manager.setAllBlackout(enabled)
            }
        case "set_as_main":
            if let id = userInfo["displayID"] as? Int,
               let display = displayByID(id) {
                manager.setAsMain(display)
            }
        case "refresh":
            manager.refresh()
        case "sleep":
            manager.sleepDisplays()
        default:
            break
        }
    }
}
