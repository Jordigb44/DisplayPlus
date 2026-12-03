import AppKit
import Carbon.HIToolbox

// MARK: - Key combination

struct HotKeyCombo: Codable, Equatable, Hashable {
    var keyCode: UInt32
    var modifiers: UInt32
    var keyLabel: String

    var modifierSymbols: [String] {
        var symbols: [String] = []
        if modifiers & UInt32(controlKey) != 0 { symbols.append("⌃") }
        if modifiers & UInt32(optionKey) != 0 { symbols.append("⌥") }
        if modifiers & UInt32(shiftKey) != 0 { symbols.append("⇧") }
        if modifiers & UInt32(cmdKey) != 0 { symbols.append("⌘") }
        return symbols
    }

    var displayString: String {
        (modifierSymbols + [keyLabel]).joined()
    }

    var hasRequiredModifier: Bool {
        modifiers & UInt32(controlKey | optionKey | cmdKey) != 0
    }

    func matches(_ other: HotKeyCombo) -> Bool {
        keyCode == other.keyCode && modifiers == other.modifiers
    }

    static func from(event: NSEvent) -> HotKeyCombo? {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        var carbonModifiers: UInt32 = 0
        if flags.contains(.control) { carbonModifiers |= UInt32(controlKey) }
        if flags.contains(.option) { carbonModifiers |= UInt32(optionKey) }
        if flags.contains(.shift) { carbonModifiers |= UInt32(shiftKey) }
        if flags.contains(.command) { carbonModifiers |= UInt32(cmdKey) }

        let combo = HotKeyCombo(
            keyCode: UInt32(event.keyCode),
            modifiers: carbonModifiers,
            keyLabel: keyLabel(for: event)
        )
        return combo.hasRequiredModifier ? combo : nil
    }

    private static func keyLabel(for event: NSEvent) -> String {
        if let special = specialKeyLabels[Int(event.keyCode)] {
            return special
        }

        if let characters = event.charactersIgnoringModifiers, !characters.isEmpty {
            if characters.count == 1, let character = characters.first, character.isLetter {
                return String(character).uppercased()
            }
            return characters.uppercased()
        }

        return "Tecla \(event.keyCode)"
    }

    private static let specialKeyLabels: [Int: String] = [
        kVK_UpArrow: "↑",
        kVK_DownArrow: "↓",
        kVK_LeftArrow: "←",
        kVK_RightArrow: "→",
        kVK_Return: "↩",
        kVK_ANSI_KeypadEnter: "⌤",
        kVK_Tab: "⇥",
        kVK_Space: "Espacio",
        kVK_Delete: "⌫",
        kVK_ForwardDelete: "⌦",
        kVK_Escape: "⎋",
        kVK_Home: "↖",
        kVK_End: "↘",
        kVK_PageUp: "⇞",
        kVK_PageDown: "⇟",
        kVK_Help: "?",
        kVK_F1: "F1",
        kVK_F2: "F2",
        kVK_F3: "F3",
        kVK_F4: "F4",
        kVK_F5: "F5",
        kVK_F6: "F6",
        kVK_F7: "F7",
        kVK_F8: "F8",
        kVK_F9: "F9",
        kVK_F10: "F10",
        kVK_F11: "F11",
        kVK_F12: "F12",
        kVK_F13: "F13",
        kVK_F14: "F14",
        kVK_F15: "F15",
        kVK_F16: "F16",
        kVK_F17: "F17",
        kVK_F18: "F18",
        kVK_F19: "F19",
        kVK_F20: "F20"
    ]
}

// MARK: - Manager

final class HotKeyManager {
    static let shared = HotKeyManager()

    enum Group: String, CaseIterable, Identifiable {
        case brightness = "Brillo y color"
        case screen = "Pantalla"
        case window = "Ventanas"
        case presets = "Presets"

        var id: String { rawValue }
    }

    enum Action: UInt32, CaseIterable, Identifiable {
        case brightnessUp = 1
        case brightnessDown = 2
        case resetBrightness = 3
        case toggleDimming = 4
        case toggleBlackout = 5
        case openWindow = 6
        case warmthUp = 7
        case warmthDown = 8
        case toggleWarmth = 9
        case resetDisplay = 10
        case toggleUnified = 11
        case openSettings = 12
        case preset1 = 101
        case preset2 = 102
        case preset3 = 103
        case preset4 = 104
        case preset5 = 105
        case preset6 = 106
        case preset7 = 107
        case preset8 = 108
        case preset9 = 109

        var id: UInt32 { rawValue }
        var storageKey: String { String(rawValue) }

        var title: String {
            switch self {
            case .brightnessUp: return "Subir brillo"
            case .brightnessDown: return "Bajar brillo"
            case .resetBrightness: return "Brillo al 100 %"
            case .toggleDimming: return "Atenuar / restaurar"
            case .toggleBlackout: return "Pantalla en negro"
            case .openWindow: return "Abrir ventana"
            case .warmthUp: return "Subir temperatura cálida"
            case .warmthDown: return "Bajar temperatura cálida"
            case .toggleWarmth: return "Temperatura cálida 40 %"
            case .resetDisplay: return "Restablecer pantalla"
            case .toggleUnified: return "Control unificado"
            case .openSettings: return "Abrir ajustes"
            case .preset1: return "Aplicar preset 1"
            case .preset2: return "Aplicar preset 2"
            case .preset3: return "Aplicar preset 3"
            case .preset4: return "Aplicar preset 4"
            case .preset5: return "Aplicar preset 5"
            case .preset6: return "Aplicar preset 6"
            case .preset7: return "Aplicar preset 7"
            case .preset8: return "Aplicar preset 8"
            case .preset9: return "Aplicar preset 9"
            }
        }

        var group: Group {
            switch self {
            case .brightnessUp, .brightnessDown, .resetBrightness,
                 .warmthUp, .warmthDown, .toggleWarmth:
                return .brightness
            case .toggleDimming, .toggleBlackout, .resetDisplay, .toggleUnified:
                return .screen
            case .openWindow, .openSettings:
                return .window
            case .preset1, .preset2, .preset3, .preset4, .preset5,
                 .preset6, .preset7, .preset8, .preset9:
                return .presets
            }
        }

        var presetIndex: Int? {
            switch self {
            case .preset1: return 0
            case .preset2: return 1
            case .preset3: return 2
            case .preset4: return 3
            case .preset5: return 4
            case .preset6: return 5
            case .preset7: return 6
            case .preset8: return 7
            case .preset9: return 8
            default: return nil
            }
        }

        static func presetAction(at index: Int) -> Action? {
            switch index {
            case 0: return .preset1
            case 1: return .preset2
            case 2: return .preset3
            case 3: return .preset4
            case 4: return .preset5
            case 5: return .preset6
            case 6: return .preset7
            case 7: return .preset8
            case 8: return .preset9
            default: return nil
            }
        }

        var defaultCombo: HotKeyCombo {
            switch self {
            case .brightnessUp: return Self.combo(kVK_UpArrow, "↑")
            case .brightnessDown: return Self.combo(kVK_DownArrow, "↓")
            case .resetBrightness: return Self.combo(kVK_ANSI_0, "0")
            case .toggleDimming: return Self.combo(kVK_ANSI_D, "D")
            case .toggleBlackout: return Self.combo(kVK_ANSI_B, "B")
            case .openWindow: return Self.combo(kVK_ANSI_P, "P")
            case .warmthUp: return Self.combo(kVK_RightArrow, "→")
            case .warmthDown: return Self.combo(kVK_LeftArrow, "←")
            case .toggleWarmth: return Self.combo(kVK_ANSI_W, "W")
            case .resetDisplay: return Self.combo(kVK_ANSI_R, "R")
            case .toggleUnified: return Self.combo(kVK_ANSI_A, "A")
            case .openSettings: return Self.combo(kVK_ANSI_Comma, ",")
            case .preset1: return Self.combo(kVK_ANSI_1, "1")
            case .preset2: return Self.combo(kVK_ANSI_2, "2")
            case .preset3: return Self.combo(kVK_ANSI_3, "3")
            case .preset4: return Self.combo(kVK_ANSI_4, "4")
            case .preset5: return Self.combo(kVK_ANSI_5, "5")
            case .preset6: return Self.combo(kVK_ANSI_6, "6")
            case .preset7: return Self.combo(kVK_ANSI_7, "7")
            case .preset8: return Self.combo(kVK_ANSI_8, "8")
            case .preset9: return Self.combo(kVK_ANSI_9, "9")
            }
        }

        private static func combo(_ key: Int, _ label: String) -> HotKeyCombo {
            HotKeyCombo(
                keyCode: UInt32(key),
                modifiers: UInt32(controlKey | optionKey),
                keyLabel: label
            )
        }
    }

    private let signature: OSType = 0x4453504C // 'DSPL'
    private var handlerRef: EventHandlerRef?
    private var hotKeyRefs: [EventHotKeyRef] = []
    private(set) var isInstalled = false

    var onAction: ((Action) -> Void)?
    /// Se llama al soltar la combinación. Permite acciones de mantener pulsado
    /// (por ejemplo, la rampa continua de brillo).
    var onRelease: ((Action) -> Void)?

    @discardableResult
    func install(bindings: [Action: HotKeyCombo]) -> [String] {
        uninstall()

        var eventTypes = [
            EventTypeSpec(
                eventClass: OSType(kEventClassKeyboard),
                eventKind: UInt32(kEventHotKeyPressed)
            ),
            EventTypeSpec(
                eventClass: OSType(kEventClassKeyboard),
                eventKind: UInt32(kEventHotKeyReleased)
            )
        ]

        let status = InstallEventHandler(
            GetApplicationEventTarget(),
            { _, event, _ -> OSStatus in
                guard let event else { return noErr }
                let kind = GetEventKind(event)
                var hotKeyID = EventHotKeyID()
                let result = GetEventParameter(
                    event,
                    EventParamName(kEventParamDirectObject),
                    EventParamType(typeEventHotKeyID),
                    nil,
                    MemoryLayout<EventHotKeyID>.size,
                    nil,
                    &hotKeyID
                )
                if result == noErr,
                   let action = Action(rawValue: hotKeyID.id) {
                    DispatchQueue.main.async {
                        if kind == UInt32(kEventHotKeyReleased) {
                            HotKeyManager.shared.onRelease?(action)
                        } else {
                            HotKeyManager.shared.onAction?(action)
                        }
                    }
                }
                return noErr
            },
            eventTypes.count,
            &eventTypes,
            nil,
            &handlerRef
        )

        guard status == noErr else {
            print("Display+: no se pudo instalar el manejador de atajos (\(status))")
            return ["No se pudo iniciar el sistema de atajos (\(status))."]
        }

        var errors: [String] = []
        for action in Action.allCases {
            guard let combo = bindings[action] else { continue }
            let result = register(action, combo: combo)
            if result != noErr {
                errors.append("\(action.title): combinación no disponible (\(result))")
                print("Display+: atajo \(action.title) no registrado (\(result))")
            }
        }

        isInstalled = true
        return errors
    }

    func uninstall() {
        for ref in hotKeyRefs {
            UnregisterEventHotKey(ref)
        }
        hotKeyRefs.removeAll()

        if let handlerRef {
            RemoveEventHandler(handlerRef)
            self.handlerRef = nil
        }
        isInstalled = false
    }

    private func register(_ action: Action, combo: HotKeyCombo) -> OSStatus {
        var ref: EventHotKeyRef?
        let hotKeyID = EventHotKeyID(signature: signature, id: action.rawValue)
        let status = RegisterEventHotKey(
            combo.keyCode,
            combo.modifiers,
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &ref
        )
        if status == noErr, let ref {
            hotKeyRefs.append(ref)
        }
        return status
    }
}
