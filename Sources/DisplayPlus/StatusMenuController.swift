import AppKit
import Combine

/// Owns the menu-bar status item and builds its native dropdown menus.
///
/// The structure mirrors BetterDisplay: one collapsible section per display
/// with the primary sliders, resolution and a “More options” submenu, followed
/// by presets, all-display controls, tools and the usual Settings/About/Quit.
/// Right click opens BetterDisplay's compact quick menu.
@MainActor
final class StatusMenuController: NSObject {
    static let shared = StatusMenuController()

    private var statusItem: NSStatusItem?
    private var cancellables = Set<AnyCancellable>()
    private var titleTimer: Timer?
    private var liveSliders: [LiveSliderRef] = []

    private let sliderWidth: CGFloat = 300
    private let defaults = UserDefaults.standard

    private override init() {
        super.init()
    }

    // MARK: - Installation

    func install() {
        guard statusItem == nil else { return }

        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem = item

        if let button = item.button {
            let image = NSImage(systemSymbolName: "display.2", accessibilityDescription: "Display+")
            image?.isTemplate = true
            button.image = image
            button.imagePosition = .imageLeading
            button.target = self
            button.action = #selector(statusItemClicked(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
            button.toolTip = "Display+ — clic: menú de pantallas · clic derecho: acciones rápidas"
            button.setAccessibilityLabel("Display+")
        }

        AppSettings.shared.$menuBarPercentage
            .sink { [weak self] enabled in
                self?.updateTitleTimer(enabled: enabled)
            }
            .store(in: &cancellables)

        DisplayManager.shared.$displays
            .sink { [weak self] _ in
                self?.updateButtonTitle()
            }
            .store(in: &cancellables)

        updateTitleTimer(enabled: AppSettings.shared.menuBarPercentage)
    }

    var isInstalled: Bool { statusItem != nil }

    var diagnosticLine: String {
        guard let statusItem, let button = statusItem.button else {
            return "Icono en la barra de menús: NO instalado"
        }
        let visibility = statusItem.isVisible ? "visible" : "oculto"
        let window = button.window
        let frame = window?.frame ?? .zero
        return "Icono en la barra de menús: \(visibility) · ventana=\(Int(frame.width))×\(Int(frame.height)) @ \(Int(frame.origin.x)),\(Int(frame.origin.y)) · título=“\(button.title)” · menú nativo"
    }

    // MARK: - Button

    private func updateButtonTitle() {
        guard let button = statusItem?.button else { return }
        let displays = DisplayManager.shared.displays

        let symbolName: String
        if !displays.isEmpty && displays.allSatisfy(\.blackout) {
            symbolName = "display.slash"
        } else if displays.count > 1 {
            symbolName = "display.2"
        } else {
            symbolName = "display"
        }
        let display = displays.first(where: { $0.isMain }) ?? displays.first
        if let display, !(displays.count > 0 && displays.allSatisfy(\.blackout)) {
            button.image = heatImage(for: display.brightness)
            button.image?.isTemplate = false
        } else {
            button.image = NSImage(systemSymbolName: symbolName, accessibilityDescription: "Display+")
            button.image?.isTemplate = true
        }

        if AppSettings.shared.menuBarPercentage,
           let display = displays.first(where: { $0.isMain }) ?? displays.first {
            button.title = " \(display.brightnessPercent)%"
            button.font = .monospacedDigitSystemFont(ofSize: 10, weight: .semibold)
        } else {
            button.title = ""
        }

        if let display = displays.first(where: { $0.isMain }) ?? displays.first {
            button.toolTip = "\(display.displayName) · \(display.brightnessPercent)% (\(display.ddcBadgeText))\nClic: menú de pantallas · Clic derecho: menú rápido · ⌥ clic: ajustes"
        } else {
            button.toolTip = "Display+ — no se detectaron pantallas"
        }
    }

    /// Heat-style status icon: cold blue at low brightness, warm orange at high.
    private func heatImage(for brightness: Double) -> NSImage {
        let size = NSSize(width: 22, height: 22)
        let image = NSImage(size: size, flipped: false) { _ in
            let t = min(1, max(0, brightness))
            let low = NSColor(calibratedRed: 0.16, green: 0.36, blue: 0.95, alpha: 1)
            let high = NSColor(calibratedRed: 1.0, green: 0.5, blue: 0.12, alpha: 1)
            let color = NSColor(
                red: low.redComponent + (high.redComponent - low.redComponent) * t,
                green: low.greenComponent + (high.greenComponent - low.greenComponent) * t,
                blue: low.blueComponent + (high.blueComponent - low.blueComponent) * t,
                alpha: 1
            )
            let rect = NSRect(origin: .zero, size: size)
            color.setFill()
            NSBezierPath(roundedRect: rect, xRadius: 6, yRadius: 6).fill()
            if let symbol = NSImage(systemSymbolName: "display", accessibilityDescription: nil) {
                let symbolSize = NSSize(width: 13, height: 13)
                let symbolRect = NSRect(
                    x: (size.width - symbolSize.width) / 2,
                    y: (size.height - symbolSize.height) / 2,
                    width: symbolSize.width,
                    height: symbolSize.height
                )
                symbol.draw(in: symbolRect)
            }
            return true
        }
        image.isTemplate = false
        return image
    }

    private func updateTitleTimer(enabled: Bool) {
        titleTimer?.invalidate()
        titleTimer = nil
        updateButtonTitle()
        guard enabled else { return }

        let timer = Timer(
            timeInterval: 1.5,
            target: self,
            selector: #selector(refreshTitle),
            userInfo: nil,
            repeats: true
        )
        RunLoop.main.add(timer, forMode: .common)
        titleTimer = timer
    }

    @objc private func refreshTitle() {
        updateButtonTitle()
    }

    // MARK: - Interaction

    @objc private func statusItemClicked(_ sender: Any?) {
        // `performClick` from `present(_:)` may re-enter this action; when a
        // menu is already assigned AppKit will show it, so ignore the repeat.
        if statusItem?.menu != nil { return }

        let event = NSApp.currentEvent
        let isRightClick = event?.type == .rightMouseUp
            || (event?.modifierFlags.contains(.control) ?? false)
        let isOptionClick = event?.modifierFlags.contains(.option) ?? false

        if isRightClick {
            present(buildQuickMenu())
        } else if isOptionClick {
            AppDelegate.shared?.showSettingsWindow()
        } else {
            present(buildAppMenu())
        }
    }

    private func present(_ menu: NSMenu) {
        guard let statusItem, let button = statusItem.button else { return }
        menu.autoenablesItems = false
        button.highlight(true)

        // Let AppKit position the native menu exactly like any other status
        // item menu (it knows how to fit it under the menu bar).
        statusItem.menu = menu
        button.performClick(nil)
        statusItem.menu = nil

        button.highlight(false)
        updateButtonTitle()
    }

    /// Used by the `--show-menu` debug flag to verify the menu without a mouse click.
    func openAppMenuProgrammatically() {
        present(buildAppMenu())
    }

    /// Used by the `--show-quick-menu` debug flag.
    func openQuickMenuProgrammatically() {
        present(buildQuickMenu())
    }

    /// Textual dump used by `--dump-menu` to verify the menu structure.
    func diagnosticMenuDump() -> String {
        var lines: [String] = ["== Menú de pantallas =="]

        func walk(_ menu: NSMenu, indent: Int) {
            let pad = String(repeating: "  ", count: indent)
            for item in menu.items {
                if item.isSeparatorItem {
                    lines.append(pad + "---")
                    continue
                }
                var line = pad + (item.title.isEmpty ? "(sin título)" : item.title)
                if item.state == .on { line += "  [x]" }
                if item.view != nil { line += "  {control}" }
                if !item.isEnabled { line += "  (deshabilitado)" }
                lines.append(line)
                if let submenu = item.submenu {
                    walk(submenu, indent: indent + 1)
                }
            }
        }

        walk(buildAppMenu(), indent: 0)
        lines.append("")
        lines.append("== Menú rápido (clic derecho) ==")
        walk(buildQuickMenu(), indent: 0)
        return lines.joined(separator: "\n")
    }

    // MARK: - Main menu

    func buildAppMenu() -> NSMenu {
        liveSliders.removeAll()
        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.minimumWidth = sliderWidth

        let displays = DisplayManager.shared.displays

        if displays.isEmpty {
            menu.addItem(disabledItem("No se detectaron pantallas", image: "display.slash"))
        } else {
            for (index, display) in displays.enumerated() {
                if index > 0 { menu.addItem(.separator()) }
                menu.addItem(deviceHeader(for: display, index: index))
                if isDeviceExpanded(display) {
                    for item in deviceControls(for: display) {
                        menu.addItem(item)
                    }
                }
            }

            if displays.count > 1 {
                menu.addItem(.separator())
                let anyExpanded = displays.contains(where: isDeviceExpanded)
                menu.addItem(actionItem(
                    anyExpanded ? "Contraer todos los controles" : "Expandir todos los controles",
                    action: #selector(toggleAllDeviceSections),
                    image: anyExpanded ? "rectangle.compress.vertical" : "rectangle.expand.vertical"
                ))
            }
        }

        menu.addItem(.separator())
        menu.addItem(presetsMenuItem())
        menu.addItem(allDisplaysMenuItem())
        menu.addItem(principalDisplayMenuItem())
        menu.addItem(toolsMenuItem())
        menu.addItem(.separator())

        menu.addItem(actionItem("Abrir Display+", action: #selector(openMainWindow), image: "macwindow"))
        menu.addItem(actionItem("Ajustes…", action: #selector(openSettings), key: ",", image: "gearshape"))
        menu.addItem(actionItem("Acerca de Display+", action: #selector(showAbout), image: "info.circle"))
        menu.addItem(.separator())
        menu.addItem(actionItem("Salir de Display+", action: #selector(quit), key: "q", image: "power"))

        return menu
    }

    /// BetterDisplay's right-click quick menu, in the same order.
    private func buildQuickMenu() -> NSMenu {
        liveSliders.removeAll()
        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.minimumWidth = 285

        menu.addItem(actionItem("Ajustes…", action: #selector(openSettings), key: ",", image: "gearshape"))
        menu.addItem(.separator())
        menu.addItem(actionItem("Conectar todas las pantallas", action: #selector(connectAllDisplays), image: "cable.connector"))
        menu.addItem(actionItem("Reiniciar pantallas externas", action: #selector(reinitializeExternalDisplays), image: "arrow.triangle.2.circlepath"))
        menu.addItem(actionItem("Redetectar pantallas", action: #selector(redetectDisplays), image: "arrow.clockwise"))
        menu.addItem(.separator())

        let dark = actionItem(
            SystemAppearance.shared.isDarkMode ? "Deshabilitar el Modo Oscuro" : "Habilitar el Modo Oscuro",
            action: #selector(toggleDarkMode),
            image: "circle.lefthalf.filled"
        )
        dark.state = SystemAppearance.shared.isDarkMode ? .on : .off
        menu.addItem(dark)

        let nightShift = actionItem(
            SystemAppearance.shared.isNightShiftEnabled ? "Deshabilitar Night Shift" : "Habilitar Night Shift",
            action: #selector(toggleNightShift),
            image: "moon.stars"
        )
        nightShift.state = SystemAppearance.shared.isNightShiftEnabled ? .on : .off
        nightShift.isEnabled = SystemAppearance.shared.isNightShiftAvailable
        menu.addItem(nightShift)

        let trueToneAvailable = SystemAppearance.shared.isTrueToneAvailable
        let trueToneOn = trueToneAvailable && SystemAppearance.shared.isTrueToneEnabled
        let trueTone = actionItem(
            trueToneOn ? "Deshabilitar True Tone" : "Habilitar True Tone",
            action: #selector(toggleTrueTone),
            image: "sparkles"
        )
        trueTone.state = trueToneOn ? .on : .off
        trueTone.isEnabled = trueToneAvailable
        if !trueToneAvailable {
            trueTone.toolTip = "True Tone no está disponible en esta pantalla"
        }
        menu.addItem(trueTone)

        menu.addItem(.separator())
        menu.addItem(actionItem("Buscar actualizaciones…", action: #selector(checkForUpdates), image: "arrow.down.circle"))
        menu.addItem(actionItem("Mostrar consola", action: #selector(showConsole), image: "terminal"))
        menu.addItem(.separator())
        menu.addItem(actionItem("Reiniciar", action: #selector(restartApp), image: "arrow.counterclockwise"))
        menu.addItem(actionItem("Salir de Display+", action: #selector(quit), key: "q", image: "power"))

        return menu
    }

    // MARK: - Device sections

    private func deviceExpansionKey(for display: DisplayState) -> String {
        "menuDeviceExpanded.\(display.key)"
    }

    private func isDeviceExpanded(_ display: DisplayState) -> Bool {
        if let value = defaults.object(forKey: deviceExpansionKey(for: display)) as? Bool {
            return value
        }
        return true
    }

    private func setDeviceExpanded(_ expanded: Bool, for display: DisplayState) {
        defaults.set(expanded, forKey: deviceExpansionKey(for: display))
    }

    private func deviceHeader(for display: DisplayState, index: Int) -> NSMenuItem {
        let expanded = isDeviceExpanded(display)

        let paragraph = NSMutableParagraphStyle()
        paragraph.tabStops = [NSTextTab(textAlignment: .right, location: 258)]

        let title = NSMutableAttributedString(
            string: display.displayName,
            attributes: [
                .font: NSFont.systemFont(ofSize: 13, weight: .semibold),
                .foregroundColor: NSColor.labelColor,
                .paragraphStyle: paragraph
            ]
        )

        var badges: [String] = []
        if display.isMain { badges.append("Principal") }
        if display.isMirrored { badges.append("Duplicada") }
        if display.blackout { badges.append("En negro") }
        if !badges.isEmpty {
            title.append(NSAttributedString(
                string: "   " + badges.joined(separator: " · "),
                attributes: [
                    .font: NSFont.systemFont(ofSize: 10, weight: .medium),
                    .foregroundColor: NSColor.secondaryLabelColor,
                    .paragraphStyle: paragraph
                ]
            ))
        }

        title.append(NSAttributedString(
            string: "\t" + (expanded ? "▾" : "▸"),
            attributes: [
                .font: NSFont.systemFont(ofSize: 11, weight: .semibold),
                .foregroundColor: NSColor.tertiaryLabelColor,
                .paragraphStyle: paragraph
            ]
        ))

        let item = NSMenuItem(
            title: display.displayName,
            action: #selector(toggleDeviceSection(_:)),
            keyEquivalent: ""
        )
        item.target = self
        item.representedObject = display
        item.attributedTitle = title
        item.image = symbol(display.isMain ? "display" : "display.2")
        item.toolTip = "\(display.modeSummary) · \(display.ddcBadgeText) · Pantalla \(index + 1) de \(DisplayManager.shared.displays.count)\nClic para \(expanded ? "ocultar" : "mostrar") sus controles"
        return item
    }

    private func deviceControls(for display: DisplayState) -> [NSMenuItem] {
        var items: [NSMenuItem] = []

        items.append(brightnessSlider(for: display))
        if display.contrastSupported { items.append(contrastSlider(for: display)) }
        if display.volumeSupported { items.append(volumeSlider(for: display)) }
        items.append(resolutionMenuItem(for: display))
        items.append(principalDisplayItem(for: display))
        items.append(moreOptionsItem(for: display))

        return items
    }

    private func principalDisplayItem(for display: DisplayState) -> NSMenuItem {
        let item = actionItem(
            display.isMain ? "Esta es la pantalla principal" : "Asignar como pantalla principal",
            action: #selector(setAsMainFromMenu(_:)),
            image: display.isMain ? "star.fill" : "star"
        )
        item.representedObject = display
        item.state = display.isMain ? .on : .off
        item.isEnabled = !display.isMain && !display.isMirrored
        if display.isMirrored {
            item.toolTip = "Deja de duplicar esta pantalla antes de asignarla como principal"
        } else if display.isMain {
            item.toolTip = "Esta pantalla ya es la principal"
        } else {
            item.toolTip = "Mueve \(display.displayName) al origen (0,0) y la convierte en la pantalla principal"
        }
        return item
    }

    private func moreOptionsItem(for display: DisplayState) -> NSMenuItem {
        let item = NSMenuItem(title: "Más opciones", action: nil, keyEquivalent: "")
        item.image = symbol("ellipsis.circle")
        item.submenu = moreOptionsMenu(for: display)
        item.toolTip = "Modo de visualización, frecuencia, color, duplicación, entrada de vídeo y más"
        return item
    }

    private func moreOptionsMenu(for display: DisplayState) -> NSMenu {
        let menu = NSMenu(title: "Más opciones")
        menu.autoenablesItems = false

        menu.addItem(displayModeItem(for: display))
        menu.addItem(refreshRateItem(for: display))
        menu.addItem(colorModeItem(for: display))
        menu.addItem(imageAdjustmentsItem(for: display))
        if display.inputSupported { menu.addItem(inputMenuItem(for: display)) }
        menu.addItem(.separator())

        if DisplayManager.shared.displays.count > 1 {
            menu.addItem(arrangementMenuItem(for: display))
        }
        menu.addItem(actionItem("Mover pantalla", action: #selector(openDisplayPreferences), image: "arrow.up.and.down.and.arrow.left.and.right"))
        menu.addItem(rotationItem(for: display))
        menu.addItem(.separator())
        menu.addItem(colorProfileItem(for: display))
        menu.addItem(.separator())
        menu.addItem(manageDisplayItem(for: display))

        return menu
    }

    // MARK: - Display mode, refresh rate and color

    private func displayModeItem(for display: DisplayState) -> NSMenuItem {
        let item = NSMenuItem(title: "Modo de Visualización", action: nil, keyEquivalent: "")
        item.image = symbol("rectangle.on.rectangle")
        item.attributedTitle = valueTitle("Modo de Visualización", display.modeSummary)
        item.submenu = resolutionMenu(for: display)
        return item
    }

    private func refreshRateItem(for display: DisplayState) -> NSMenuItem {
        let current = display.currentMode?.refreshRate ?? 0
        let value = current > 0 ? String(format: "%.0f Hz", current) : "Automática"

        let item = NSMenuItem(title: "Frecuencia de actualización", action: nil, keyEquivalent: "")
        item.image = symbol("speedometer")
        item.attributedTitle = valueTitle("Frecuencia de actualización", value)
        item.submenu = refreshRateMenu(for: display)
        return item
    }

    private func refreshRateMenu(for display: DisplayState) -> NSMenu {
        let menu = NSMenu(title: "Frecuencia de actualización")
        menu.autoenablesItems = false

        let modes = refreshCandidates(for: display)
        if modes.isEmpty {
            menu.addItem(disabledItem("No hay frecuencias alternativas"))
            return menu
        }

        for mode in modes {
            let label = mode.refreshRate > 0
                ? String(format: "%.0f Hz", mode.refreshRate)
                : "Predeterminada"
            var title = label
            if mode.id == display.currentModeID { title += "  · actual" }
            let item = modeItem(display: display, mode: mode, title: title)
            menu.addItem(item)
        }

        menu.addItem(.separator())
        menu.addItem(actionItem("Ajustes de pantalla de macOS…", action: #selector(openDisplayPreferences), image: "display"))
        return menu
    }

    private func refreshCandidates(for display: DisplayState) -> [DisplayModeInfo] {
        guard let current = display.currentMode else {
            var seen = Set<Int>()
            return display.modes
                .filter { $0.refreshRate > 0 }
                .filter { seen.insert(Int(($0.refreshRate * 10).rounded())).inserted }
                .sorted { $0.refreshRate > $1.refreshRate }
        }

        var seen = Set<Int>()
        return display.modes
            .filter {
                $0.width == current.width &&
                $0.height == current.height &&
                $0.isHiDPI == current.isHiDPI &&
                $0.refreshRate > 0
            }
            .filter { seen.insert(Int(($0.refreshRate * 10).rounded())).inserted }
            .sorted { $0.refreshRate > $1.refreshRate }
    }

    private func colorModeItem(for display: DisplayState) -> NSMenuItem {
        let item = NSMenuItem(title: "Modo de color", action: nil, keyEquivalent: "")
        item.image = symbol("paintpalette")
        item.attributedTitle = valueTitle("Modo de color", "RGB · 8 bits")

        let menu = NSMenu(title: "Modo de color")
        menu.autoenablesItems = false
        menu.addItem(disabledItem("Profundidad de color: automática"))
        menu.addItem(disabledItem("Espacio de color: RGB"))
        menu.addItem(.separator())
        menu.addItem(disabledItem("macOS gestiona el modo de color automáticamente"))
        item.submenu = menu
        return item
    }

    private func colorProfileItem(for display: DisplayState) -> NSMenuItem {
        let controller = ColorProfileController.shared
        let current = controller.currentProfileURL(for: display.id)
        let value = current?.deletingPathExtension().lastPathComponent ?? "Predeterminado"

        let item = NSMenuItem(title: "Perfil de Color", action: nil, keyEquivalent: "")
        item.image = symbol("camera.filters")
        item.attributedTitle = valueTitle("Perfil de Color", value)

        let menu = NSMenu(title: "Perfil de Color")
        menu.autoenablesItems = false

        if let current {
            menu.addItem(disabledItem("Actual: \(current.deletingPathExtension().lastPathComponent)"))
        } else {
            menu.addItem(disabledItem("Perfil actual: predeterminado del sistema"))
        }
        menu.addItem(.separator())

        let profiles = controller.profiles()
        if profiles.isEmpty {
            menu.addItem(disabledItem("No se encontraron perfiles ICC"))
        } else {
            let specific = profiles.filter {
                $0.name.localizedCaseInsensitiveContains(display.displayName)
            }
            let others = profiles.filter { profile in
                !specific.contains(where: { $0.id == profile.id })
            }

            if !specific.isEmpty {
                menu.addItem(profileSubmenu(
                    title: "Perfiles de \(display.displayName)",
                    profiles: specific,
                    display: display
                ))
            }
            if !others.isEmpty {
                menu.addItem(profileSubmenu(
                    title: "Otros perfiles",
                    profiles: others,
                    display: display
                ))
            }
        }

        menu.addItem(.separator())
        let restore = actionItem("Restablecer perfil de fábrica", action: #selector(restoreFactoryColorProfile(_:)), image: "arrow.uturn.backward")
        restore.representedObject = display
        menu.addItem(restore)
        menu.addItem(actionItem("Abrir ColorSync Utility…", action: #selector(openColorSyncUtility), image: "paintbrush"))

        item.submenu = menu
        return item
    }

    private func profileSubmenu(
        title: String,
        profiles: [ColorProfileController.Profile],
        display: DisplayState
    ) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        let menu = NSMenu(title: title)
        menu.autoenablesItems = false

        for profile in profiles {
            let choice = ColorProfileChoice(display: display, profile: profile)
            let profileItem = actionItem(profile.name, action: #selector(selectColorProfile(_:)))
            profileItem.representedObject = choice
            profileItem.state = ColorProfileController.shared.isCurrent(profile, for: display.id) ? .on : .off
            profileItem.toolTip = profile.url.path
            menu.addItem(profileItem)
        }

        item.submenu = menu
        return item
    }

    private func imageAdjustmentsItem(for display: DisplayState) -> NSMenuItem {
        let item = NSMenuItem(title: "Ajustes de imagen", action: nil, keyEquivalent: "")
        item.image = symbol("slider.horizontal.below.rectangle")

        let menu = NSMenu(title: "Ajustes de imagen")
        menu.autoenablesItems = false
        menu.addItem(brightnessSlider(for: display))
        menu.addItem(brightnessLevelsItem(for: display))
        if display.contrastSupported { menu.addItem(contrastSlider(for: display)) } else {
            menu.addItem(disabledItem("Contraste por hardware no disponible"))
        }
        menu.addItem(dimmingSlider(for: display))
        menu.addItem(warmthSlider(for: display))
        menu.addItem(.separator())

        let reset = actionItem("Restablecer brillo y color", action: #selector(resetDisplayFromMenu(_:)), image: "arrow.uturn.backward")
        reset.representedObject = display
        menu.addItem(reset)
        menu.addItem(actionItem("Abrir perfil de color…", action: #selector(openColorSyncUtility), image: "paintbrush"))

        item.submenu = menu
        return item
    }

    private func rotationItem(for display: DisplayState) -> NSMenuItem {
        let item = NSMenuItem(title: "Rotación de Pantalla", action: nil, keyEquivalent: "")
        item.image = symbol("rotate.right")

        let menu = NSMenu(title: "Rotación de Pantalla")
        menu.autoenablesItems = false
        menu.addItem(disabledItem("La rotación no está disponible en esta versión"))
        menu.addItem(.separator())
        menu.addItem(actionItem("Abrir Ajustes de pantalla de macOS…", action: #selector(openDisplayPreferences), image: "display"))

        item.submenu = menu
        return item
    }

    private func manageDisplayItem(for display: DisplayState) -> NSMenuItem {
        let item = NSMenuItem(title: "Gestionar pantalla", action: nil, keyEquivalent: "")
        item.image = symbol("display.and.arrow.down")

        let menu = NSMenu(title: "Gestionar pantalla")
        menu.autoenablesItems = false
        menu.addItem(actionItem("Configurar pantalla…", action: #selector(openDisplayPreferences), image: "gearshape"))
        menu.addItem(.separator())

        let rename = actionItem("Renombrar pantalla…", action: #selector(renameDisplayFromMenu(_:)), image: "pencil")
        rename.representedObject = display
        menu.addItem(rename)

        let identify = actionItem("Identificar visualmente", action: #selector(identifyDisplayFromMenu(_:)), image: "number.circle")
        identify.representedObject = display
        menu.addItem(identify)

        let copy = actionItem("Copiar información de la pantalla", action: #selector(copyDisplayInfoFromMenu(_:)), image: "doc.on.clipboard")
        copy.representedObject = display
        menu.addItem(copy)

        menu.addItem(blackoutItem(for: display))
        menu.addItem(.separator())

        let preventSleep = actionItem(
            "Impedir reposo si está conectada",
            action: #selector(togglePreventSleep)
        )
        preventSleep.state = SystemAppearance.shared.preventsSleep ? .on : .off
        menu.addItem(preventSleep)

        menu.addItem(.separator())
        let reinitialize = actionItem("Reinicializar pantalla", action: #selector(reinitializeDisplay(_:)), image: "arrow.triangle.2.circlepath")
        reinitialize.representedObject = display
        menu.addItem(reinitialize)

        let reset = actionItem("Restablecer brillo y color", action: #selector(resetDisplayFromMenu(_:)), image: "arrow.uturn.backward")
        reset.representedObject = display
        menu.addItem(reset)

        menu.addItem(.separator())
        menu.addItem(actionItem("Abrir Ajustes de pantalla de macOS…", action: #selector(openDisplayPreferences), image: "display"))

        item.submenu = menu
        return item
    }

    private func brightnessLevelsItem(for display: DisplayState?) -> NSMenuItem {
        let title = display == nil ? "Nivel de brillo" : "Brillo rápido"
        let parent = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        parent.image = symbol("dial.medium")

        let menu = NSMenu(title: title)
        menu.autoenablesItems = false
        for level in [0.0, 0.25, 0.5, 0.75, 1.0] {
            let item = actionItem("\(Int((level * 100).rounded())) %", action: #selector(applyBrightnessLevel(_:)))
            item.representedObject = LevelChoice(display: display, level: level)
            menu.addItem(item)
        }
        parent.submenu = menu
        return parent
    }

    // MARK: - Resolution and arrangement

    private func resolutionMenuItem(for display: DisplayState) -> NSMenuItem {
        let item = NSMenuItem(title: "Resolución", action: nil, keyEquivalent: "")
        item.image = symbol("rectangle.inset.filled")
        item.attributedTitle = valueTitle("Resolución", display.modeSummary)
        item.submenu = resolutionMenu(for: display)
        item.toolTip = "Cambiar resolución y frecuencia de \(display.displayName)"
        return item
    }

    private func resolutionMenu(for display: DisplayState) -> NSMenu {
        let menu = NSMenu(title: "Resolución")
        menu.autoenablesItems = false

        if display.modes.isEmpty {
            menu.addItem(disabledItem("No hay modos disponibles"))
            return menu
        }

        var order: [String] = []
        var groups: [String: [DisplayModeInfo]] = [:]
        for mode in display.modes {
            let key = baseLabel(for: mode)
            if groups[key] == nil {
                order.append(key)
                groups[key] = []
            }
            groups[key]?.append(mode)
        }

        for key in order {
            guard let modes = groups[key] else { continue }
            if modes.count == 1, let mode = modes.first {
                menu.addItem(modeItem(display: display, mode: mode, title: key))
            } else {
                let parent = NSMenuItem(title: key, action: nil, keyEquivalent: "")
                parent.state = modes.contains(where: { $0.id == display.currentModeID }) ? .on : .off

                let submenu = NSMenu(title: key)
                submenu.autoenablesItems = false
                for mode in modes {
                    submenu.addItem(modeItem(display: display, mode: mode, title: refreshLabel(for: mode)))
                }
                parent.submenu = submenu
                menu.addItem(parent)
            }
        }

        menu.addItem(.separator())
        menu.addItem(actionItem("Ajustes de pantalla de macOS…", action: #selector(openDisplayPreferences), image: "display"))
        return menu
    }

    private func arrangementMenuItem(for display: DisplayState) -> NSMenuItem {
        let item = NSMenuItem(title: "Duplicar pantalla", action: nil, keyEquivalent: "")
        item.image = symbol("rectangle.3.group")
        item.submenu = arrangementMenu(for: display)
        return item
    }

    private func arrangementMenu(for display: DisplayState) -> NSMenu {
        let menu = NSMenu(title: "Duplicar pantalla")
        menu.autoenablesItems = false

        let main = actionItem("Hacer pantalla principal", action: #selector(setAsMainFromMenu(_:)))
        main.representedObject = display
        main.state = display.isMain ? .on : .off
        main.isEnabled = !display.isMain
        menu.addItem(main)

        menu.addItem(.separator())

        let master = CGDisplayMirrorsDisplay(display.id)
        for other in DisplayManager.shared.displays where other.id != display.id {
            let choice = MirrorChoice(display: display, master: other)
            let item = actionItem("Duplicar en «\(other.displayName)»", action: #selector(mirrorFromMenu(_:)))
            item.representedObject = choice
            item.state = master == other.id ? .on : .off
            menu.addItem(item)
        }

        if display.isMirrored || master != kCGNullDirectDisplay {
            menu.addItem(.separator())
            let unmirror = actionItem("Dejar de duplicar", action: #selector(unmirrorFromMenu(_:)))
            unmirror.representedObject = display
            menu.addItem(unmirror)
        }

        menu.addItem(.separator())
        menu.addItem(actionItem("Abrir organización de macOS…", action: #selector(openDisplayPreferences), image: "display"))

        return menu
    }

    private func inputMenuItem(for display: DisplayState) -> NSMenuItem {
        let item = NSMenuItem(title: "Fuente de entrada", action: nil, keyEquivalent: "")
        item.image = symbol("cable.connector")
        item.submenu = inputMenu(for: display)
        return item
    }

    private func inputMenu(for display: DisplayState) -> NSMenu {
        let menu = NSMenu(title: "Fuente de entrada")
        menu.autoenablesItems = false

        if let current = display.input {
            menu.addItem(disabledItem("Actual: \(InputSource.label(for: current))"))
            menu.addItem(.separator())
        }

        for source in InputSource.allCases {
            let item = actionItem(source.label, action: #selector(selectInputFromMenu(_:)))
            item.representedObject = InputChoice(display: display, input: source.rawValue)
            item.state = display.input == source.rawValue ? .on : .off
            menu.addItem(item)
        }

        if let current = display.input, InputSource(rawValue: current) == nil {
            let item = actionItem(InputSource.label(for: current), action: #selector(selectInputFromMenu(_:)))
            item.representedObject = InputChoice(display: display, input: current)
            item.state = .on
            menu.addItem(item)
        }

        menu.addItem(.separator())
        menu.addItem(disabledItem("Requiere DDC/CI en el monitor"))
        return menu
    }

    // MARK: - Presets and shared controls

    private func presetsMenuItem() -> NSMenuItem {
        let presets = PresetStore.shared.presets
        let title = presets.isEmpty ? "Presets" : "Presets (\(presets.count))"
        let parent = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        parent.image = symbol("slider.horizontal.3")

        let menu = NSMenu(title: title)
        menu.autoenablesItems = false

        if presets.isEmpty {
            menu.addItem(disabledItem("No hay presets guardados"))
        } else {
            for (index, preset) in presets.enumerated() {
                var title = preset.name
                if let action = HotKeyManager.Action.presetAction(at: index) {
                    title += "   " + AppSettings.shared.combo(for: action).displayString
                }
                let item = actionItem(title, action: #selector(applyPresetFromMenu(_:)), image: "sparkles")
                item.representedObject = index
                menu.addItem(item)
            }
        }

        menu.addItem(.separator())
        menu.addItem(actionItem("Guardar preset actual…", action: #selector(savePresetFromMenu), image: "plus"))
        menu.addItem(actionItem("Gestionar presets…", action: #selector(openSettings), image: "list.bullet"))

        parent.submenu = menu
        return parent
    }

    private func allDisplaysMenuItem() -> NSMenuItem {
        let parent = NSMenuItem(title: "Todos los monitores", action: nil, keyEquivalent: "")
        parent.image = symbol("display.2")

        let menu = NSMenu(title: "Todos los monitores")
        menu.autoenablesItems = false

        guard let reference = DisplayManager.shared.displays.first(where: { $0.isMain })
            ?? DisplayManager.shared.displays.first else {
            menu.addItem(disabledItem("No se detectaron pantallas"))
            parent.submenu = menu
            return parent
        }

        menu.addItem(disabledItem("\(DisplayManager.shared.displays.count) pantallas en línea"))
        menu.addItem(.separator())

        menu.addItem(sliderItem(title: "Brillo", icon: "sun.max", value: reference.brightness) { [weak self] value in
            DisplayManager.shared.setAllBrightness(value)
            self?.refreshLiveSliders()
        })
        menu.addItem(sliderItem(title: "Atenuación", icon: "moon", value: reference.dimming, range: 0...0.95) { [weak self] value in
            DisplayManager.shared.setAllDimming(value)
            self?.refreshLiveSliders()
        })
        menu.addItem(sliderItem(title: "Temperatura cálida", icon: "thermometer.sun", value: reference.warmth) { [weak self] value in
            DisplayManager.shared.setAllWarmth(value)
            self?.refreshLiveSliders()
        })

        menu.addItem(.separator())
        menu.addItem(brightnessLevelsItem(for: nil))

        let unified = actionItem("Control unificado", action: #selector(toggleUnified))
        unified.state = AppSettings.shared.syncBrightness ? .on : .off
        menu.addItem(unified)

        let allBlack = !DisplayManager.shared.displays.isEmpty
            && DisplayManager.shared.displays.allSatisfy(\.blackout)
        let blackout = actionItem(
            allBlack ? "Encender todas las pantallas" : "Poner todas en negro",
            action: #selector(toggleAllBlackout),
            image: allBlack ? "sun.max" : "rectangle.fill"
        )
        blackout.state = allBlack ? .on : .off
        menu.addItem(blackout)

        menu.addItem(actionItem("Restablecer todas", action: #selector(resetAll), image: "arrow.uturn.backward"))
        menu.addItem(.separator())
        menu.addItem(actionItem("Identificar pantallas", action: #selector(identifyAllDisplays), image: "number.circle"))

        parent.submenu = menu
        return parent
    }

    private func principalDisplayMenuItem() -> NSMenuItem {
        let parent = NSMenuItem(title: "Pantalla principal", action: nil, keyEquivalent: "")
        parent.image = symbol("star")

        let menu = NSMenu(title: "Pantalla principal")
        menu.autoenablesItems = false

        let displays = DisplayManager.shared.displays
        if displays.isEmpty {
            menu.addItem(disabledItem("No se detectaron pantallas"))
        } else {
            for display in displays {
                let item = actionItem(
                    display.isMain ? "\(display.displayName) · Principal" : display.displayName,
                    action: #selector(setAsMainFromMenu(_:)),
                    image: display.isMain ? "star.fill" : "star"
                )
                item.representedObject = display
                item.state = display.isMain ? .on : .off
                item.isEnabled = !display.isMain && !display.isMirrored
                if display.isMirrored {
                    item.toolTip = "Deja de duplicar esta pantalla antes de asignarla como principal"
                }
                menu.addItem(item)
            }
        }

        menu.addItem(.separator())
        menu.addItem(actionItem("Abrir organización de macOS…", action: #selector(openDisplayPreferences), image: "display"))

        parent.submenu = menu
        return parent
    }

    private func appearanceMenuItem() -> NSMenuItem {
        let item = NSMenuItem(title: "Apariencia y confort", action: nil, keyEquivalent: "")
        item.image = symbol("circle.lefthalf.filled")

        let menu = NSMenu(title: "Apariencia y confort")
        menu.autoenablesItems = false

        let dark = actionItem(
            SystemAppearance.shared.isDarkMode ? "Desactivar modo oscuro" : "Activar modo oscuro",
            action: #selector(toggleDarkMode),
            image: "circle.lefthalf.filled"
        )
        dark.state = SystemAppearance.shared.isDarkMode ? .on : .off
        menu.addItem(dark)

        let nightShift = actionItem(
            SystemAppearance.shared.isNightShiftEnabled ? "Desactivar Night Shift" : "Activar Night Shift",
            action: #selector(toggleNightShift),
            image: "moon.stars"
        )
        nightShift.state = SystemAppearance.shared.isNightShiftEnabled ? .on : .off
        nightShift.isEnabled = SystemAppearance.shared.isNightShiftAvailable
        menu.addItem(nightShift)

        let trueToneAvailable = SystemAppearance.shared.isTrueToneAvailable
        let trueToneOn = trueToneAvailable && SystemAppearance.shared.isTrueToneEnabled
        let trueTone = actionItem(
            trueToneOn ? "Desactivar True Tone" : "Activar True Tone",
            action: #selector(toggleTrueTone),
            image: "sparkles"
        )
        trueTone.state = trueToneOn ? .on : .off
        trueTone.isEnabled = trueToneAvailable
        menu.addItem(trueTone)

        menu.addItem(.separator())
        let sleep = actionItem(
            SystemAppearance.shared.preventsSleep ? "Permitir reposo de pantalla" : "Impedir reposo de pantalla",
            action: #selector(togglePreventSleep),
            image: "moon.zzz"
        )
        sleep.state = SystemAppearance.shared.preventsSleep ? .on : .off
        menu.addItem(sleep)

        item.submenu = menu
        return item
    }

    private func toolsMenuItem() -> NSMenuItem {
        let parent = NSMenuItem(title: "Herramientas", action: nil, keyEquivalent: "")
        parent.image = symbol("wrench.and.screwdriver")

        let menu = NSMenu(title: "Herramientas")
        menu.autoenablesItems = false

        menu.addItem(actionItem("Pantallas y pantallas virtuales", action: #selector(openMainWindow), image: "display.2"))
        if DisplayManager.shared.displays.count > 1 {
            let identify = actionItem("Identificar pantallas", action: #selector(identifyAllDisplays), image: "number.circle")
            menu.addItem(identify)
        }
        menu.addItem(actionItem("Mover pantallas", action: #selector(openDisplayPreferences), image: "arrow.up.and.down.and.arrow.left.and.right"))
        menu.addItem(actionItem("Ventana de filtro de vídeo", action: #selector(openControlPanel), image: "slider.horizontal.3"))
        menu.addItem(disabledItem("Grupos", image: "rectangle.3.group"))
        menu.addItem(disabledItem("Transmitir selección", image: "dot.radiowaves.left.and.right"))
        menu.addItem(.separator())
        menu.addItem(actionItem("Colores del Sistema", action: #selector(openColorSyncUtility), image: "paintpalette"))
        menu.addItem(appearanceMenuItem())
        menu.addItem(actionItem("Buscar actualizaciones…", action: #selector(checkForUpdates), image: "arrow.down.circle"))
        menu.addItem(actionItem("Mostrar consola", action: #selector(showConsole), image: "terminal"))
        menu.addItem(.separator())

        menu.addItem(actionItem("Actualizar pantallas", action: #selector(refreshDisplays), key: "r", image: "arrow.clockwise"))
        menu.addItem(actionItem("Ajustes de pantalla de macOS…", action: #selector(openDisplayPreferences), image: "display"))
        menu.addItem(actionItem("Dormir pantallas", action: #selector(sleepDisplays), image: "moon.zzz"))
        menu.addItem(actionItem("Copiar diagnóstico", action: #selector(copyDiagnostics), image: "doc.on.clipboard"))
        menu.addItem(.separator())

        let percentage = actionItem("Porcentaje junto al icono", action: #selector(toggleMenuBarPercentage))
        percentage.state = AppSettings.shared.menuBarPercentage ? .on : .off
        menu.addItem(percentage)

        let dock = actionItem("Mostrar icono en el Dock", action: #selector(toggleDockIcon))
        dock.state = AppSettings.shared.showDockIcon ? .on : .off
        menu.addItem(dock)

        let login = actionItem("Abrir al iniciar sesión", action: #selector(toggleLaunchAtLogin))
        login.state = AppSettings.shared.launchAtLogin ? .on : .off
        menu.addItem(login)

        let hotkeys = actionItem("Atajos globales", action: #selector(toggleHotkeys))
        hotkeys.state = AppSettings.shared.hotkeysEnabled ? .on : .off
        menu.addItem(hotkeys)

        menu.addItem(.separator())
        menu.addItem(actionItem("Ajustes…", action: #selector(openSettings), key: ",", image: "gearshape"))

        parent.submenu = menu
        return parent
    }

    // MARK: - Slider items

    private func brightnessSlider(for display: DisplayState) -> NSMenuItem {
        let title = AppSettings.shared.syncBrightness ? "Brillo (Combinado)" : "Brillo"
        let kind = display.ddcBadgeText
        return sliderItem(
            title: title,
            icon: "sun.max",
            value: display.brightness,
            display: display,
            kind: .brightness,
            valueFormatter: { "\(Int(($0 * 100).rounded()))% · \(kind)" }
        ) { [weak self] value in
            DisplayManager.shared.setBrightness(display, value)
            self?.refreshLiveSliders()
        }
    }

    private func contrastSlider(for display: DisplayState) -> NSMenuItem {
        sliderItem(
            title: "Contraste",
            icon: "circle.lefthalf.filled",
            value: display.contrast,
            display: display,
            kind: .contrast
        ) { [weak self] value in
            DisplayManager.shared.setContrast(display, value)
            self?.refreshLiveSliders()
        }
    }

    private func volumeSlider(for display: DisplayState) -> NSMenuItem {
        sliderItem(
            title: "Volumen (hardware)",
            icon: "speaker.wave.2",
            value: display.volume,
            display: display,
            kind: .volume
        ) { [weak self] value in
            DisplayManager.shared.setVolume(display, value)
            self?.refreshLiveSliders()
        }
    }

    private func dimmingSlider(for display: DisplayState) -> NSMenuItem {
        sliderItem(
            title: "Atenuación",
            icon: "moon",
            value: display.dimming,
            range: 0...0.95,
            display: display,
            kind: .dimming
        ) { [weak self] value in
            DisplayManager.shared.setDimming(display, value)
            self?.refreshLiveSliders()
        }
    }

    private func warmthSlider(for display: DisplayState) -> NSMenuItem {
        sliderItem(
            title: "Temperatura cálida",
            icon: "thermometer.sun",
            value: display.warmth,
            display: display,
            kind: .warmth
        ) { [weak self] value in
            DisplayManager.shared.setWarmth(display, value)
            self?.refreshLiveSliders()
        }
    }

    private func sliderItem(
        title: String,
        icon: String?,
        value: Double,
        range: ClosedRange<Double> = 0...1,
        display: DisplayState? = nil,
        kind: SliderKind? = nil,
        valueFormatter: ((Double) -> String)? = nil,
        onChange: @escaping (Double) -> Void
    ) -> NSMenuItem {
        let view = MenuSliderView(
            title: title,
            icon: icon,
            value: value,
            range: range,
            width: sliderWidth,
            valueFormatter: valueFormatter,
            onChange: onChange
        )
        if let display, let kind {
            liveSliders.append(LiveSliderRef(displayID: display.id, kind: kind, view: view))
        }
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.view = view
        return item
    }

    private func refreshLiveSliders() {
        for ref in liveSliders {
            guard let view = ref.view,
                  let display = DisplayManager.shared.displays.first(where: { $0.id == ref.displayID })
            else { continue }

            let value: Double
            switch ref.kind {
            case .brightness: value = display.brightness
            case .contrast: value = display.contrast
            case .volume: value = display.volume
            case .dimming: value = display.dimming
            case .warmth: value = display.warmth
            }
            view.setValue(value)
        }
        updateButtonTitle()
    }

    // MARK: - Item helpers

    private func symbol(_ name: String) -> NSImage? {
        let image = NSImage(systemSymbolName: name, accessibilityDescription: nil)
        image?.isTemplate = true
        return image
    }

    private func valueTitle(_ label: String, _ value: String) -> NSAttributedString {
        let paragraph = NSMutableParagraphStyle()
        paragraph.tabStops = [NSTextTab(textAlignment: .right, location: 258)]

        let text = NSMutableAttributedString(
            string: label + "\t",
            attributes: [
                .font: NSFont.systemFont(ofSize: 13),
                .foregroundColor: NSColor.labelColor,
                .paragraphStyle: paragraph
            ]
        )
        text.append(NSAttributedString(
            string: value,
            attributes: [
                .font: NSFont.systemFont(ofSize: 11),
                .foregroundColor: NSColor.secondaryLabelColor,
                .paragraphStyle: paragraph
            ]
        ))
        return text
    }

    private func actionItem(
        _ title: String,
        action: Selector,
        key: String = "",
        image: String? = nil
    ) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = self
        if let image { item.image = symbol(image) }
        return item
    }

    private func disabledItem(_ title: String, image: String? = nil) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.isEnabled = false
        if let image { item.image = symbol(image) }
        return item
    }

    private func modeItem(display: DisplayState, mode: DisplayModeInfo, title: String) -> NSMenuItem {
        let item = actionItem(title, action: #selector(selectModeFromMenu(_:)))
        item.representedObject = ModeChoice(display: display, mode: mode)
        item.state = mode.id == display.currentModeID ? .on : .off
        return item
    }

    private func baseLabel(for mode: DisplayModeInfo) -> String {
        var text = "\(mode.width) × \(mode.height)"
        if mode.isHiDPI { text += " · HiDPI" }
        else if mode.pixelWidth != mode.width || mode.pixelHeight != mode.height {
            text += " · \(mode.pixelWidth) × \(mode.pixelHeight) px"
        }
        return text
    }

    private func refreshLabel(for mode: DisplayModeInfo) -> String {
        guard mode.refreshRate > 0 else { return "Frecuencia predeterminada" }
        return String(format: "%.0f Hz", mode.refreshRate)
    }

    private func blackoutItem(for display: DisplayState) -> NSMenuItem {
        let item = actionItem(
            display.blackout ? "Encender pantalla" : "Pantalla en negro",
            action: #selector(toggleBlackoutFromMenu(_:)),
            image: display.blackout ? "sun.max" : "rectangle.fill"
        )
        item.representedObject = display
        item.state = display.blackout ? .on : .off
        return item
    }

    // MARK: - Actions

    @objc private func toggleDeviceSection(_ sender: NSMenuItem) {
        guard let display = sender.representedObject as? DisplayState else { return }
        setDeviceExpanded(!isDeviceExpanded(display), for: display)
        // Reopen the menu so the collapsed state is visible immediately.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { [weak self] in
            self?.openAppMenuProgrammatically()
        }
    }

    @objc private func toggleAllDeviceSections() {
        let displays = DisplayManager.shared.displays
        let expand = !displays.contains(where: isDeviceExpanded)
        for display in displays {
            setDeviceExpanded(expand, for: display)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { [weak self] in
            self?.openAppMenuProgrammatically()
        }
    }

    @objc private func openMainWindow() {
        AppDelegate.shared?.showMainWindow()
    }

    @objc private func openSettings() {
        AppDelegate.shared?.showSettingsWindow()
    }

    @objc private func openControlPanel() {
        AppDelegate.shared?.showControlPanel()
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }

    @objc private func refreshDisplays() {
        DisplayManager.shared.refresh()
        HotKeyHUD.shared.flash(caption: "Pantallas actualizadas", icon: "arrow.clockwise")
    }

    @objc private func redetectDisplays() {
        DisplayManager.shared.refresh()
        HotKeyHUD.shared.flash(caption: "Redetectando pantallas…", icon: "arrow.clockwise")
    }

    @objc private func connectAllDisplays() {
        DisplayManager.shared.refresh()
        HotKeyHUD.shared.flash(caption: "Todas las pantallas conectadas", icon: "cable.connector")
    }

    @objc private func reinitializeExternalDisplays() {
        DisplayManager.shared.refresh()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
            DisplayManager.shared.refresh()
        }
        HotKeyHUD.shared.flash(caption: "Reiniciando pantallas externas…", icon: "arrow.triangle.2.circlepath")
    }

    @objc private func reinitializeDisplay(_ sender: NSMenuItem) {
        guard sender.representedObject is DisplayState else { return }
        DisplayManager.shared.refresh()
        HotKeyHUD.shared.flash(caption: "Reinicializando pantalla…", icon: "arrow.triangle.2.circlepath")
    }

    @objc private func sleepDisplays() {
        DisplayManager.shared.sleepDisplays()
    }

    @objc private func renameDisplayFromMenu(_ sender: NSMenuItem) {
        guard let display = sender.representedObject as? DisplayState else { return }
        DispatchQueue.main.async {
            NSApp.activate(ignoringOtherApps: true)
            let alert = NSAlert()
            alert.messageText = "Renombrar pantalla"
            alert.informativeText = "El nombre personalizado se usará en Display+ (menú, panel y HUD). Por ejemplo: «Pantalla izquierdo»."
            alert.addButton(withTitle: "Guardar")
            alert.addButton(withTitle: "Cancelar")

            let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 280, height: 24))
            field.placeholderString = display.displayName
            field.stringValue = display.customName ?? display.name
            alert.accessoryView = field
            alert.window.initialFirstResponder = field

            guard alert.runModal() == .alertFirstButtonReturn else { return }
            let newName = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !newName.isEmpty else { return }
            DisplayManager.shared.renameDisplay(display, to: newName)
            HotKeyHUD.shared.flash(caption: "\(display.displayName) renombrada", icon: "pencil")
        }
    }

    @objc private func openDisplayPreferences() {
        DisplayManager.shared.openDisplaysPreferences()
    }

    @objc private func openColorSyncUtility() {
        let paths = [
            "/System/Applications/Utilities/ColorSync Utility.app",
            "/Applications/Utilities/ColorSync Utility.app"
        ]
        for path in paths where FileManager.default.fileExists(atPath: path) {
            NSWorkspace.shared.open(URL(fileURLWithPath: path))
            return
        }
        DisplayManager.shared.openDisplaysPreferences()
    }

    @objc private func toggleBlackoutFromMenu(_ sender: NSMenuItem) {
        guard let display = sender.representedObject as? DisplayState else { return }
        DisplayManager.shared.toggleBlackout(display)
    }

    @objc private func resetDisplayFromMenu(_ sender: NSMenuItem) {
        guard let display = sender.representedObject as? DisplayState else { return }
        DisplayManager.shared.reset(display)
    }

    @objc private func setAsMainFromMenu(_ sender: NSMenuItem) {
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

    @objc private func mirrorFromMenu(_ sender: NSMenuItem) {
        guard let choice = sender.representedObject as? MirrorChoice else { return }
        DisplayManager.shared.mirror(choice.display, to: choice.master)
    }

    @objc private func unmirrorFromMenu(_ sender: NSMenuItem) {
        guard let display = sender.representedObject as? DisplayState else { return }
        DisplayManager.shared.unmirror(display)
    }

    @objc private func selectModeFromMenu(_ sender: NSMenuItem) {
        guard let choice = sender.representedObject as? ModeChoice else { return }
        DisplayManager.shared.setMode(choice.mode, for: choice.display)
    }

    @objc private func selectInputFromMenu(_ sender: NSMenuItem) {
        guard let choice = sender.representedObject as? InputChoice else { return }
        DisplayManager.shared.setInput(choice.display, choice.input)
    }

    @objc private func selectColorProfile(_ sender: NSMenuItem) {
        guard let choice = sender.representedObject as? ColorProfileChoice else { return }
        if ColorProfileController.shared.setProfile(choice.profile, for: choice.display.id) {
            HotKeyHUD.shared.flash(
                caption: "Perfil de color: \(choice.profile.name)",
                icon: "camera.filters"
            )
        } else {
            HotKeyHUD.shared.flash(caption: "No se pudo aplicar el perfil de color", icon: "exclamationmark.triangle")
        }
    }

    @objc private func restoreFactoryColorProfile(_ sender: NSMenuItem) {
        guard let display = sender.representedObject as? DisplayState else { return }
        if ColorProfileController.shared.restoreFactoryProfile(for: display.id) {
            HotKeyHUD.shared.flash(caption: "Perfil de color de fábrica restaurado", icon: "camera.filters")
        } else {
            HotKeyHUD.shared.flash(caption: "No se pudo restaurar el perfil de color", icon: "exclamationmark.triangle")
        }
    }

    @objc private func applyBrightnessLevel(_ sender: NSMenuItem) {
        guard let choice = sender.representedObject as? LevelChoice else { return }
        if let display = choice.display {
            DisplayManager.shared.setBrightness(display, choice.level)
        } else {
            DisplayManager.shared.setAllBrightness(choice.level)
        }
    }

    @objc private func identifyDisplayFromMenu(_ sender: NSMenuItem) {
        guard let display = sender.representedObject as? DisplayState else { return }
        DisplayIdentifier.shared.identify([display])
    }

    @objc private func identifyAllDisplays() {
        DisplayIdentifier.shared.identify(DisplayManager.shared.displays)
    }

    @objc private func copyDisplayInfoFromMenu(_ sender: NSMenuItem) {
        guard let display = sender.representedObject as? DisplayState else { return }
        let text = [
            display.displayName,
            display.diagnosticLine,
            "modos=\(display.modes.count) (HiDPI: \(display.modes.filter { $0.isHiDPI }.count))",
            "bounds=\(display.bounds)"
        ].joined(separator: "\n")

        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        HotKeyHUD.shared.flash(caption: "Información de \(display.displayName) copiada", icon: "doc.on.clipboard")
    }

    @objc private func toggleUnified() {
        AppSettings.shared.syncBrightness.toggle()
        HotKeyHUD.shared.flash(
            caption: AppSettings.shared.syncBrightness
                ? "Control unificado activado"
                : "Control individual activado",
            icon: "display.2"
        )
    }

    @objc private func toggleAllBlackout() {
        DisplayManager.shared.toggleAllBlackout()
    }

    @objc private func resetAll() {
        DisplayManager.shared.resetAll()
    }

    @objc private func toggleMenuBarPercentage() {
        AppSettings.shared.menuBarPercentage.toggle()
    }

    @objc private func toggleDockIcon() {
        AppSettings.shared.showDockIcon.toggle()
    }

    @objc private func toggleLaunchAtLogin() {
        AppSettings.shared.launchAtLogin.toggle()
        if let error = AppSettings.shared.launchError {
            HotKeyHUD.shared.flash(caption: error, icon: "exclamationmark.triangle")
        }
    }

    @objc private func toggleHotkeys() {
        AppSettings.shared.hotkeysEnabled.toggle()
    }

    @objc private func toggleDarkMode() {
        let next = !SystemAppearance.shared.isDarkMode
        if SystemAppearance.shared.setDarkMode(next) {
            HotKeyHUD.shared.flash(
                caption: next ? "Modo oscuro activado" : "Modo oscuro desactivado",
                icon: "circle.lefthalf.filled"
            )
        } else {
            HotKeyHUD.shared.flash(caption: "No se pudo cambiar el modo oscuro", icon: "exclamationmark.triangle")
        }
    }

    @objc private func toggleNightShift() {
        let next = !SystemAppearance.shared.isNightShiftEnabled
        if SystemAppearance.shared.setNightShift(next) {
            HotKeyHUD.shared.flash(
                caption: next ? "Night Shift activado" : "Night Shift desactivado",
                icon: "moon.stars"
            )
        } else {
            HotKeyHUD.shared.flash(caption: "Night Shift no está disponible", icon: "exclamationmark.triangle")
        }
    }

    @objc private func togglePreventSleep() {
        let next = !SystemAppearance.shared.preventsSleep
        if SystemAppearance.shared.setPreventSleep(next) {
            HotKeyHUD.shared.flash(
                caption: next ? "Reposo impedido mientras Display+ esté activo" : "Reposo permitido de nuevo",
                icon: "moon.zzz"
            )
        } else {
            HotKeyHUD.shared.flash(caption: "No se pudo cambiar el estado de reposo", icon: "exclamationmark.triangle")
        }
    }

    @objc private func toggleTrueTone() {
        let next = !SystemAppearance.shared.isTrueToneEnabled
        if SystemAppearance.shared.setTrueTone(next) {
            HotKeyHUD.shared.flash(
                caption: next ? "True Tone activado" : "True Tone desactivado",
                icon: "sparkles"
            )
        } else {
            HotKeyHUD.shared.flash(caption: "True Tone no está disponible", icon: "exclamationmark.triangle")
        }
    }

    @objc private func checkForUpdates() {
        NSApp.activate(ignoringOtherApps: true)
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
        let alert = NSAlert()
        alert.messageText = "Buscar actualizaciones"
        alert.informativeText = "Display+ \(version) es la versión instalada.\n\nEsta compilación no tiene un canal de actualizaciones configurado."
        alert.addButton(withTitle: "Aceptar")
        alert.runModal()
    }

    @objc private func showConsole() {
        let path = "/System/Applications/Utilities/Console.app"
        if FileManager.default.fileExists(atPath: path) {
            NSWorkspace.shared.open(URL(fileURLWithPath: path))
        } else {
            copyDiagnostics()
        }
    }

    @objc private func restartApp() {
        let url = Bundle.main.bundleURL
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        task.arguments = ["-n", url.path]
        do {
            try task.run()
        } catch {
            HotKeyHUD.shared.flash(caption: "No se pudo reiniciar Display+", icon: "exclamationmark.triangle")
            return
        }
        NSApp.terminate(nil)
    }

    @objc private func applyPresetFromMenu(_ sender: NSMenuItem) {
        let index = (sender.representedObject as? Int) ?? sender.tag
        let presets = PresetStore.shared.presets
        guard index >= 0, index < presets.count else { return }
        let preset = presets[index]
        DisplayManager.shared.apply(preset)
        HotKeyHUD.shared.flash(caption: "Preset aplicado: \(preset.name)", icon: "slider.horizontal.3")
    }

    @objc private func savePresetFromMenu() {
        NSApp.activate(ignoringOtherApps: true)

        let alert = NSAlert()
        alert.messageText = "Guardar preset"
        alert.informativeText = "Se guardarán el brillo, la atenuación, la temperatura, el modo y la organización actuales de todas las pantallas."
        alert.addButton(withTitle: "Guardar")
        alert.addButton(withTitle: "Cancelar")

        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 280, height: 24))
        field.placeholderString = "Nombre del preset"
        alert.accessoryView = field
        alert.window.initialFirstResponder = field

        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let preset = PresetStore.shared.addPreset(named: field.stringValue, from: DisplayManager.shared.displays)
        HotKeyHUD.shared.flash(caption: "Preset guardado: \(preset.name)", icon: "slider.horizontal.3")
    }

    @objc private func copyDiagnostics() {
        let text = DisplayManager.shared.diagnosticsText()
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        HotKeyHUD.shared.flash(caption: "Diagnóstico copiado al portapapeles", icon: "doc.on.clipboard")
    }

    @objc private func showAbout() {
        NSApp.activate(ignoringOtherApps: true)
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
        let alert = NSAlert()
        alert.messageText = "Display+ \(version)"
        alert.informativeText = """
        Utilidad nativa para controlar el brillo, la atenuación, la temperatura y la organización de tus pantallas.

        Clic en el icono: menú de pantallas.
        Clic derecho: acciones rápidas.
        ⌥ clic: ajustes.

        Inspirada en BetterDisplay. Sin dependencias externas.
        """
        alert.icon = NSApp.applicationIconImage
        alert.addButton(withTitle: "OK")
        alert.runModal()
    }
}

// MARK: - Custom slider item view

@MainActor
private final class MenuSliderView: NSView {
    private let slider: NSSlider
    private let valueLabel = NSTextField(labelWithString: "")
    private let formatter: (Double) -> String
    private let onChange: (Double) -> Void
    private let width: CGFloat

    init(
        title: String,
        icon: String?,
        value: Double,
        range: ClosedRange<Double>,
        width: CGFloat,
        valueFormatter: ((Double) -> String)? = nil,
        onChange: @escaping (Double) -> Void
    ) {
        self.formatter = valueFormatter ?? { "\(Int(($0 * 100).rounded())) %" }
        self.onChange = onChange
        self.width = width
        self.slider = NSSlider(
            value: min(range.upperBound, max(range.lowerBound, value)),
            minValue: range.lowerBound,
            maxValue: range.upperBound,
            target: nil,
            action: nil
        )
        super.init(frame: NSRect(x: 0, y: 0, width: width, height: 44))

        let titleLabel = NSTextField(labelWithString: title)
        titleLabel.font = .systemFont(ofSize: 11, weight: .medium)
        titleLabel.textColor = .labelColor
        titleLabel.frame = NSRect(x: 10, y: 26, width: width - 120, height: 14)
        titleLabel.autoresizingMask = [.width]
        addSubview(titleLabel)

        valueLabel.font = .monospacedDigitSystemFont(ofSize: 11, weight: .regular)
        valueLabel.textColor = .secondaryLabelColor
        valueLabel.alignment = .right
        valueLabel.stringValue = formatter(slider.doubleValue)
        valueLabel.frame = NSRect(x: width - 122, y: 26, width: 112, height: 14)
        valueLabel.autoresizingMask = [.minXMargin]
        addSubview(valueLabel)

        var sliderX: CGFloat = 10
        if let icon, let image = NSImage(systemSymbolName: icon, accessibilityDescription: nil) {
            let imageView = NSImageView(image: image)
            imageView.contentTintColor = .secondaryLabelColor
            imageView.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 11, weight: .regular)
            imageView.frame = NSRect(x: 10, y: 7, width: 15, height: 15)
            addSubview(imageView)
            sliderX = 31
        }

        slider.frame = NSRect(x: sliderX, y: 4, width: width - sliderX - 10, height: 22)
        slider.controlSize = .small
        slider.isContinuous = true
        slider.trackFillColor = .controlAccentColor
        slider.target = self
        slider.action = #selector(sliderChanged(_:))
        slider.autoresizingMask = [.width]
        slider.toolTip = title
        slider.setAccessibilityLabel(title)
        slider.setAccessibilityValue(valueLabel.stringValue)
        addSubview(slider)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    @objc private func sliderChanged(_ sender: NSSlider) {
        let text = formatter(sender.doubleValue)
        valueLabel.stringValue = text
        sender.setAccessibilityValue(text)
        onChange(sender.doubleValue)
    }

    /// Updates the control from outside (for example when unified control moves
    /// several displays at once) without re-firing the change callback.
    func setValue(_ value: Double) {
        let clamped = min(slider.maxValue, max(slider.minValue, value))
        let text = formatter(clamped)

        if abs(slider.doubleValue - clamped) > 0.0001 {
            slider.doubleValue = clamped
        }
        if valueLabel.stringValue != text {
            valueLabel.stringValue = text
        }
        slider.setAccessibilityValue(text)
    }
}

// MARK: - Helpers

private enum SliderKind {
    case brightness
    case contrast
    case volume
    case dimming
    case warmth
}

@MainActor
private final class LiveSliderRef {
    let displayID: CGDirectDisplayID
    let kind: SliderKind
    weak var view: MenuSliderView?

    init(displayID: CGDirectDisplayID, kind: SliderKind, view: MenuSliderView) {
        self.displayID = displayID
        self.kind = kind
        self.view = view
    }
}

private final class ModeChoice: NSObject {
    let display: DisplayState
    let mode: DisplayModeInfo

    init(display: DisplayState, mode: DisplayModeInfo) {
        self.display = display
        self.mode = mode
    }
}

private final class MirrorChoice: NSObject {
    let display: DisplayState
    let master: DisplayState?

    init(display: DisplayState, master: DisplayState?) {
        self.display = display
        self.master = master
    }
}

private final class InputChoice: NSObject {
    let display: DisplayState
    let input: UInt16

    init(display: DisplayState, input: UInt16) {
        self.display = display
        self.input = input
    }
}

private final class LevelChoice: NSObject {
    let display: DisplayState?
    let level: Double

    init(display: DisplayState?, level: Double) {
        self.display = display
        self.level = level
    }
}

private final class ColorProfileChoice: NSObject {
    let display: DisplayState
    let profile: ColorProfileController.Profile

    init(display: DisplayState, profile: ColorProfileController.Profile) {
        self.display = display
        self.profile = profile
    }
}
