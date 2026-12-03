import AppKit
import CoreGraphics
import Foundation

/// Controlador de línea de comandos para Display+.
///
/// Si hay una instancia de la app ejecutándose, el comando se escribe en un
/// archivo IPC para que sea esa instancia la que aplique el cambio (así la
/// capa de atenuación permanece visible). Si no hay ninguna instancia, el CLI
/// aplica el cambio directamente y mantiene el proceso vivo brevemente.
@MainActor
final class CLIController {
    static let shared = CLIController()

    /// Paso de los comandos incrementales del CLI (10 %).
    static let brightnessStep = 0.10
    static let brightnessStepPercent = Int((brightnessStep * 100).rounded())

    private let commandsDirectoryURL = URL(fileURLWithPath: "/tmp/DisplayPlusCLICommands", isDirectory: true)
    private let mainBundleID = "pro.displayplus.app"

    /// Caché de pantallas (id + nombre visible) escrita por la app. Permite al
    /// CLI resolver nombres y renombrados sin cargar AppKit ni el gestor.
    static let displaysCacheURL = URL(fileURLWithPath: "/tmp/DisplayPlusDisplays.json")

    @MainActor
    static func writeDisplaysCache(_ displays: [DisplayState]) {
        let entries = displays.map { display -> [String: Any] in
            ["id": Int(display.id), "name": display.displayName]
        }
        guard let data = try? JSONSerialization.data(withJSONObject: ["displays": entries]) else {
            return
        }
        try? data.write(to: displaysCacheURL, options: .atomic)
    }

    private init() {}

    /// Ejecuta el comando CLI indicado por los argumentos.
    /// Devuelve `true` si se reconoció y ejecutó un comando.
    func run(arguments: [String]) -> Bool {
        guard arguments.count > 1 else { return false }

        let command = arguments[1]
        let args = Array(arguments.dropFirst(2))

        // Comandos de solo lectura: se resuelven en este proceso.
        switch command {
        case "--help", "-h":
            printHelp()
            return true
        case "--status", "-s":
            printStatus()
            return true
        case "--list-displays", "-l":
            printDisplays()
            return true
        case "--diagnostics":
            print(DisplayManager.shared.diagnosticsText())
            return true
        default:
            break
        }

        guard Self.changeCommands.contains(command) else {
            print("Comando desconocido: \(command)")
            print("Usa 'DisplayPlus --help' para ver los comandos disponibles.")
            return true
        }

        // Con la app abierta no hace falta crear un DisplayManager (enumerar
        // modos y escanear DDC): la app resuelve la pantalla y aplica el
        // cambio. Así el CLI responde en milisegundos.
        let appRunning = isMainAppRunning()
        guard let payload = makePayload(for: command, args: args, resolveDisplays: !appRunning) else {
            return true
        }

        if appRunning {
            writePayload(payload)
            printConfirmation(for: command, payload: payload, resolveDisplays: false)
            // La app en ejecución aplicará el cambio; este proceso termina.
            return true
        }

        applyLocally(payload)
        showBrightnessHUD(for: payload)
        printConfirmation(for: command, payload: payload, resolveDisplays: true)
        // Sin app ejecutándose, mantenemos el HUD y las capas visibles 2 s.
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
            exit(0)
        }
        RunLoop.main.run()
        return true
    }

    /// Muestra el OSD de brillo cuando el CLI aplica el cambio por su cuenta.
    private func showBrightnessHUD(for payload: [String: Any]) {
        let manager = DisplayManager.shared
        let command = payload["command"] as? String

        switch command {
        case "set_brightness", "ajustar_brillo", "brillo_mas", "brillo_menos":
            if let id = payload["displayID"] as? Int,
               let display = manager.displays.first(where: { $0.id == CGDirectDisplayID(id) }) {
                HotKeyHUD.shared.showBrightness(display: display)
            }
        case "set_all_brightness", "ajustar_todo_el_brillo",
             "todo_el_brillo_mas", "todo_el_brillo_menos":
            if let display = manager.displays.first(where: { $0.isMain }) ?? manager.displays.first {
                HotKeyHUD.shared.showBrightness(display: display)
            }
        default:
            break
        }
    }

    // MARK: - Comandos que cambian estado

    private static let changeCommands: Set<String> = [
        "--set-brightness",
        "--set-all-brightness",
        "--ajustar-brillo",
        "--ajustar-todo-el-brillo",
        "--brillo-mas",
        "--brillo-menos",
        "--todo-el-brillo-mas",
        "--todo-el-brillo-menos",
        "--set-dimming",
        "--set-all-dimming",
        "--toggle-blackout",
        "--set-all-blackout",
        "--set-as-main",
        "--refresh",
        "--sleep"
    ]

    /// Convierte la sintaxis de CLI a la sintaxis interna usada por AppDelegate.
    ///
    /// Cuando la app está abierta (`resolveDisplays == false`) se envía el
    /// identificador de pantalla tal cual y es la app quien lo resuelve; así
    /// este proceso no necesita crear un `DisplayManager`.
    private func makePayload(for command: String,
                             args: [String],
                             resolveDisplays: Bool) -> [String: Any]? {
        func displayPayload(_ internalName: String,
                            identifier: String,
                            extra: [String: Any] = [:]) -> [String: Any]? {
            var payload = extra
            payload["command"] = internalName

            if resolveDisplays {
                guard let display = findDisplay(by: identifier) else {
                    print("No se encontró la pantalla '\(identifier)'. Usa --list-displays.")
                    return nil
                }
                payload["displayID"] = Int(display.id)
            } else {
                guard let displayID = findFastDisplayID(by: identifier) else {
                    print("No se encontró la pantalla '\(identifier)'. Usa --list-displays.")
                    return nil
                }
                payload["displayID"] = Int(displayID)
                payload["displayIdentifier"] = identifier
            }
            return payload
        }

        switch command {
        case "--set-brightness":
            guard args.count >= 2,
                  let value = Double(args[1]) else {
                print("Uso: DisplayPlus --set-brightness <pantalla|id> <0..1>")
                return nil
            }
            return displayPayload("set_brightness", identifier: args[0], extra: ["value": value])

        case "--set-all-brightness":
            guard let value = args.first.flatMap(Double.init) else {
                print("Uso: DisplayPlus --set-all-brightness <0..1>")
                return nil
            }
            return ["command": "set_all_brightness", "value": value]

        case "--ajustar-brillo":
            guard args.count >= 2,
                  let delta = Double(args[1]) else {
                print("Uso: DisplayPlus --ajustar-brillo <pantalla|id> <-0.10|0.10|...>")
                print("  Ejemplo: --ajustar-brillo \"PHL 243V7\" -0.10   (bajar 10 %)")
                return nil
            }
            return displayPayload("ajustar_brillo", identifier: args[0], extra: ["delta": delta])

        case "--ajustar-todo-el-brillo":
            guard let delta = args.first.flatMap(Double.init) else {
                print("Uso: DisplayPlus --ajustar-todo-el-brillo <-0.10|0.10|...>")
                print("  Ejemplo: --ajustar-todo-el-brillo -0.10   (bajar 10 % en todas)")
                return nil
            }
            return ["command": "ajustar_todo_el_brillo", "delta": delta]

        case "--brillo-mas":
            guard let identifier = args.first else {
                print("Uso: DisplayPlus --brillo-mas <pantalla|id>")
                return nil
            }
            return displayPayload("brillo_mas", identifier: identifier)

        case "--brillo-menos":
            guard let identifier = args.first else {
                print("Uso: DisplayPlus --brillo-menos <pantalla|id>")
                return nil
            }
            return displayPayload("brillo_menos", identifier: identifier)

        case "--todo-el-brillo-mas":
            return ["command": "todo_el_brillo_mas"]

        case "--todo-el-brillo-menos":
            return ["command": "todo_el_brillo_menos"]

        case "--set-dimming":
            guard args.count >= 2,
                  let value = Double(args[1]) else {
                print("Uso: DisplayPlus --set-dimming <pantalla|id> <0..1>")
                return nil
            }
            return displayPayload("set_dimming", identifier: args[0], extra: ["value": value])

        case "--set-all-dimming":
            guard let value = args.first.flatMap(Double.init) else {
                print("Uso: DisplayPlus --set-all-dimming <0..1>")
                return nil
            }
            return ["command": "set_all_dimming", "value": value]

        case "--toggle-blackout":
            guard let identifier = args.first else {
                print("Uso: DisplayPlus --toggle-blackout <pantalla|id>")
                return nil
            }
            return displayPayload("toggle_blackout", identifier: identifier)

        case "--set-all-blackout":
            guard let enabled = args.first.flatMap(Bool.init(_:)) else {
                print("Uso: DisplayPlus --set-all-blackout <true|false>")
                return nil
            }
            return ["command": "set_all_blackout", "enabled": enabled]

        case "--set-as-main":
            guard let identifier = args.first else {
                print("Uso: DisplayPlus --set-as-main <pantalla|id>")
                return nil
            }
            return displayPayload("set_as_main", identifier: identifier)

        case "--refresh":
            return ["command": "refresh"]

        case "--sleep":
            return ["command": "sleep"]

        default:
            return nil
        }
    }

    /// Aplica el comando en este proceso (cuando no hay app ejecutándose).
    private func applyLocally(_ payload: [String: Any]) {
        let manager = DisplayManager.shared

        func displayByID(_ id: Int) -> DisplayState? {
            manager.displays.first { $0.id == CGDirectDisplayID(id) }
        }

        switch payload["command"] as? String {
        case "set_brightness":
            if let id = payload["displayID"] as? Int,
               let value = payload["value"] as? Double,
               let display = displayByID(id) {
                manager.setBrightness(display, value)
            }
        case "set_all_brightness":
            if let value = payload["value"] as? Double {
                manager.setAllBrightness(value)
            }
        case "ajustar_brillo":
            if let id = payload["displayID"] as? Int,
               let delta = payload["delta"] as? Double,
               let display = displayByID(id) {
                manager.setBrightness(display, max(0, min(1, display.brightness + delta)))
            }
        case "ajustar_todo_el_brillo":
            if let delta = payload["delta"] as? Double {
                manager.adjustAllBrightness(by: delta)
            }
        case "brillo_mas":
            if let id = payload["displayID"] as? Int,
               let display = displayByID(id) {
                manager.setBrightness(display, max(0, min(1, display.brightness + Self.brightnessStep)))
            }
        case "brillo_menos":
            if let id = payload["displayID"] as? Int,
               let display = displayByID(id) {
                manager.setBrightness(display, max(0, min(1, display.brightness - Self.brightnessStep)))
            }
        case "todo_el_brillo_mas":
            manager.adjustAllBrightness(by: Self.brightnessStep)
        case "todo_el_brillo_menos":
            manager.adjustAllBrightness(by: -Self.brightnessStep)
        case "set_dimming":
            if let id = payload["displayID"] as? Int,
               let value = payload["value"] as? Double,
               let display = displayByID(id) {
                manager.setDimming(display, value)
            }
        case "set_all_dimming":
            if let value = payload["value"] as? Double {
                manager.setAllDimming(value)
            }
        case "toggle_blackout":
            if let id = payload["displayID"] as? Int,
               let display = displayByID(id) {
                manager.toggleBlackout(display)
            }
        case "set_all_blackout":
            if let enabled = payload["enabled"] as? Bool {
                manager.setAllBlackout(enabled)
            }
        case "set_as_main":
            if let id = payload["displayID"] as? Int,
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

    // MARK: - IPC

    private func isMainAppRunning() -> Bool {
        let ownPID = ProcessInfo.processInfo.processIdentifier
        return NSRunningApplication.runningApplications(withBundleIdentifier: mainBundleID)
            .contains { $0.processIdentifier != ownPID }
    }

    /// Escribe cada comando en su propio archivo. Así, si se ejecutan varios
    /// comandos seguidos, ninguno sobrescribe al anterior y la app los aplica
    /// todos en orden.
    private func writePayload(_ payload: [String: Any]) {
        var payload = payload
        payload["createdAt"] = Date().timeIntervalSince1970
        guard let data = try? JSONSerialization.data(withJSONObject: payload) else { return }

        let fileManager = FileManager.default
        try? fileManager.createDirectory(at: commandsDirectoryURL, withIntermediateDirectories: true)

        let timestamp = String(format: "%020.0f", Date().timeIntervalSince1970 * 1_000_000_000)
        let fileName = "\(timestamp)-\(UUID().uuidString).json"
        let fileURL = commandsDirectoryURL.appendingPathComponent(fileName)
        try? data.write(to: fileURL, options: .atomic)
    }

    // MARK: - Salida por terminal

    private func printConfirmation(for command: String,
                                   payload: [String: Any],
                                   resolveDisplays: Bool) {
        switch command {
        case "--set-brightness":
            if let value = payload["value"] as? Double {
                if let identifier = payload["displayIdentifier"] as? String {
                    print("Brillo de \(identifier): \(Int(value * 100))% (establecido)")
                } else if let id = payload["displayID"] as? Int,
                          let display = findDisplay(by: String(id)) {
                    printBrightnessResult(display: display, value: value, action: "establecido")
                } else {
                    print("Brillo establecido a \(Int(value * 100))%")
                }
            }
        case "--set-all-brightness":
            if let value = payload["value"] as? Double {
                print("Brillo de todas las pantallas establecido a \(Int(value * 100))%")
                if resolveDisplays { printSoftwareWarning() }
            }
        case "--ajustar-brillo":
            if let delta = payload["delta"] as? Double {
                print("Brillo ajustado \(signedPercent(delta))")
                if resolveDisplays { printSoftwareWarning() }
            }
        case "--ajustar-todo-el-brillo":
            if let delta = payload["delta"] as? Double {
                print("Brillo de todas las pantallas ajustó \(signedPercent(delta))")
                if resolveDisplays { printSoftwareWarning() }
            }
        case "--brillo-mas":
            print("Brillo subió \(Self.brightnessStepPercent) %")
            if resolveDisplays { printSoftwareWarning() }
        case "--brillo-menos":
            print("Brillo bajó \(Self.brightnessStepPercent) %")
            if resolveDisplays { printSoftwareWarning() }
        case "--todo-el-brillo-mas":
            print("Brillo de todas las pantallas subió \(Self.brightnessStepPercent) %")
            if resolveDisplays { printSoftwareWarning() }
        case "--todo-el-brillo-menos":
            print("Brillo de todas las pantallas bajó \(Self.brightnessStepPercent) %")
            if resolveDisplays { printSoftwareWarning() }
        case "--set-dimming":
            if let value = payload["value"] as? Double {
                print("Atenuación establecida a \(Int(value * 100))%")
            }
        case "--set-all-dimming":
            if let value = payload["value"] as? Double {
                print("Atenuación de todas las pantallas establecida a \(Int(value * 100))%")
            }
        case "--toggle-blackout":
            print("Pantalla en negro alternada")
        case "--set-all-blackout":
            if let enabled = payload["enabled"] as? Bool {
                print("Todas las pantallas en negro: \(enabled)")
            }
        case "--set-as-main":
            print("Pantalla asignada como principal")
        case "--refresh":
            print("Pantallas refrescadas")
        case "--sleep":
            print("Pantallas durmiendo")
        default:
            break
        }
    }

    private func signedPercent(_ value: Double) -> String {
        let percent = Int((value * 100).rounded())
        return percent >= 0 ? "+\(percent) %" : "\(percent) %"
    }

    private func printSoftwareWarning() {
        let displays = DisplayManager.shared.displays
        if !displays.isEmpty && displays.allSatisfy({ $0.brightnessKind == .software }) {
            print("⚠️  Control por SOFTWARE: usa una capa de atenuación sobre la pantalla.")
        }
    }

    private func printBrightnessResult(display: DisplayState, value: Double, action: String) {
        let pct = Int(value * 100)
        if display.brightnessKind == .software {
            print("⚠️  Brillo de \(display.displayName): \(pct)% (\(action)) — control por SOFTWARE (capa de atenuación, no brillo del hardware)")
        } else {
            print("Brillo de \(display.displayName): \(pct)% (\(action)) — \(display.brightnessKind.label)")
        }
    }

    // MARK: - Ayuda

    private func printHelp() {
        print("""
        Display+ - Control de monitores desde la línea de comandos

        Uso: DisplayPlus <comando> [argumentos]

        Comandos:
          --status, -s                    Mostrar estado de las pantallas
          --list-displays, -l             Listar pantallas detectadas
          --set-brightness <pantalla> <0..1>   Ajustar brillo de una pantalla
          --set-all-brightness <0..1>          Ajustar brillo de todas las pantallas
          --ajustar-brillo <pantalla> <delta>  Ajustar brillo relativo (p. ej. -0.10)
          --ajustar-todo-el-brillo <delta>     Ajustar brillo relativo en todas
          --brillo-mas <pantalla>              Subir brillo 10 % en una pantalla
          --brillo-menos <pantalla>            Bajar brillo 10 % en una pantalla
          --todo-el-brillo-mas                 Subir brillo 10 % en todas las pantallas
          --todo-el-brillo-menos               Bajar brillo 10 % en todas las pantallas
          --set-dimming <pantalla> <0..1>      Ajustar atenuación de una pantalla
          --set-all-dimming <0..1>             Ajustar atenuación de todas las pantallas
          --toggle-blackout <pantalla>         Alternar pantalla en negro
          --set-all-blackout <true|false>      Todas las pantallas en negro
          --set-as-main <pantalla>             Asignar pantalla principal
          --refresh                          Volver a detectar pantallas
          --sleep                            Dormir pantallas
          --diagnostics                      Mostrar diagnóstico completo
          --help, -h                         Mostrar esta ayuda

        La <pantalla> puede ser el nombre detectado (p. ej. "PHL 243V7") o su
        ID numérico de CoreGraphics.
        """)
    }

    // MARK: - Estado

    private func printStatus() {
        let displays = DisplayManager.shared.displays
        guard !displays.isEmpty else {
            print("No se detectaron pantallas.")
            return
        }
        print("=== Estado de pantallas ===")
        for display in displays {
            print("""
              \(display.displayName) [id=\(display.id)]
                Modo: \(display.modeSummary)
                Brillo: \(display.brightnessPercent)% (\(display.brightnessKind.label))
                Principal: \(display.isMain) | Duplicada: \(display.isMirrored) | En negro: \(display.blackout)
                DDC: \(display.ddcAvailable ? "sí" : "no")
            """)
        }
    }

    private func printDisplays() {
        let displays = DisplayManager.shared.displays
        guard !displays.isEmpty else {
            print("No se detectaron pantallas.")
            return
        }
        print("=== Pantallas detectadas ===")
        for (index, display) in displays.enumerated() {
            print("\(index + 1). \(display.displayName) [id=\(display.id)] - \(display.modeSummary)")
        }
    }

    // MARK: - Búsqueda

    /// Resuelve una pantalla por nombre o ID sin construir un `DisplayManager`
    /// (evita enumerar modos y escanear DDC). Se usa cuando la app ya está
    /// abierta y será ella quien aplique el cambio.
    private func findFastDisplayID(by identifier: String) -> CGDirectDisplayID? {
        // Camino habitual: la caché de la app ya tiene id + nombre, sin tocar
        // CoreGraphics ni AppKit (mucho más rápido).
        if let cachedID = cachedDisplayID(for: identifier, onlineIDs: nil) {
            return cachedID
        }

        if let numericID = UInt32(identifier) {
            return numericID
        }

        var count: UInt32 = 0
        guard CGGetOnlineDisplayList(0, nil, &count) == .success else { return nil }

        var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
        guard CGGetOnlineDisplayList(count, &ids, &count) == .success else { return nil }

        if let cachedID = cachedDisplayID(for: identifier, onlineIDs: Set(ids)) {
            return cachedID
        }

        var customNames: [String: String] = [:]
        if let data = UserDefaults.standard.data(forKey: "displayNames"),
           let decoded = try? JSONDecoder().decode([String: String].self, from: data) {
            customNames = decoded
        }

        var seenKeys = Set<String>()
        var candidates: [(id: CGDirectDisplayID, name: String)] = []
        for (index, displayID) in ids.enumerated() {
            let isBuiltIn = CGDisplayIsBuiltin(displayID) != 0
            let key = DisplayManager.displayKey(
                vendor: CGDisplayVendorNumber(displayID),
                model: CGDisplayModelNumber(displayID),
                serial: CGDisplaySerialNumber(displayID),
                isBuiltIn: isBuiltIn,
                index: index,
                seenKeys: &seenKeys
            )
            let detectedName = NSScreen.screen(for: displayID)?.localizedName ?? ""
            candidates.append((displayID, customNames[key] ?? detectedName))
        }

        if let match = candidates.first(where: {
            $0.name.localizedCaseInsensitiveCompare(identifier) == .orderedSame
        }) {
            return match.id
        }

        return candidates.first(where: {
            $0.name.localizedCaseInsensitiveContains(identifier)
        })?.id
    }

    /// Consulta la caché escrita por la app (nombres detectados y renombrados).
    private func cachedDisplayID(for identifier: String,
                                 onlineIDs: Set<CGDirectDisplayID>?) -> CGDirectDisplayID? {
        guard let data = try? Data(contentsOf: Self.displaysCacheURL),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let entries = json["displays"] as? [[String: Any]] else {
            return nil
        }

        let candidates: [(id: CGDirectDisplayID, name: String)] = entries.compactMap { entry in
            guard let rawID = entry["id"] as? Int,
                  let name = entry["name"] as? String else { return nil }
            let id = CGDirectDisplayID(rawID)
            if let onlineIDs, !onlineIDs.contains(id) { return nil }
            return (id, name)
        }

        if let numericID = UInt32(identifier),
           candidates.contains(where: { $0.id == numericID }) {
            return numericID
        }

        if let match = candidates.first(where: {
            $0.name.localizedCaseInsensitiveCompare(identifier) == .orderedSame
        }) {
            return match.id
        }

        return candidates.first(where: {
            $0.name.localizedCaseInsensitiveContains(identifier)
        })?.id
    }

    private func findDisplay(by identifier: String) -> DisplayState? {
        let displays = DisplayManager.shared.displays

        if let id = UInt32(identifier),
           let display = displays.first(where: { $0.id == id }) {
            return display
        }

        if let display = displays.first(where: {
            $0.displayName.localizedCaseInsensitiveCompare(identifier) == .orderedSame
        }) {
            return display
        }

        return displays.first(where: {
            $0.displayName.localizedCaseInsensitiveContains(identifier)
        })
    }
}

private extension Bool {
    init?(_ string: String) {
        switch string.lowercased() {
        case "true", "1", "yes", "y", "on": self = true
        case "false", "0", "no", "n", "off": self = false
        default: return nil
        }
    }
}
