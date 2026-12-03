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

    private let commandFileURL = URL(fileURLWithPath: "/tmp/DisplayPlusCLICommand.json")
    private let mainBundleID = "pro.displayplus.app"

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

        guard let payload = makePayload(for: command, args: args) else {
            return true
        }

        if isMainAppRunning() {
            writePayload(payload)
            printConfirmation(for: command, payload: payload)
            // La app en ejecución aplicará el cambio; este proceso termina.
            return true
        }

        applyLocally(payload)
        printConfirmation(for: command, payload: payload)
        // Sin app ejecutándose, mantenemos las capas de atenuación visibles.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
            exit(0)
        }
        RunLoop.main.run()
        return true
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
    private func makePayload(for command: String, args: [String]) -> [String: Any]? {
        switch command {
        case "--set-brightness":
            guard args.count >= 2,
                  let value = Double(args[1]) else {
                print("Uso: DisplayPlus --set-brightness <pantalla|id> <0..1>")
                return nil
            }
            guard let display = findDisplay(by: args[0]) else {
                print("No se encontró la pantalla '\(args[0])'. Usa --list-displays.")
                return nil
            }
            return ["command": "set_brightness", "displayID": Int(display.id), "value": value]

        case "--set-all-brightness":
            guard let value = args.first.flatMap(Double.init) else {
                print("Uso: DisplayPlus --set-all-brightness <0..1>")
                return nil
            }
            return ["command": "set_all_brightness", "value": value]

        case "--ajustar-brillo":
            guard args.count >= 2,
                  let delta = Double(args[1]) else {
                print("Uso: DisplayPlus --ajustar-brillo <pantalla|id> <-0.05|0.05|...>")
                print("  Ejemplo: --ajustar-brillo \"PHL 243V7\" -0.05   (bajar 5 %)")
                return nil
            }
            guard let display = findDisplay(by: args[0]) else {
                print("No se encontró la pantalla '\(args[0])'. Usa --list-displays.")
                return nil
            }
            return ["command": "ajustar_brillo", "displayID": Int(display.id), "delta": delta]

        case "--ajustar-todo-el-brillo":
            guard let delta = args.first.flatMap(Double.init) else {
                print("Uso: DisplayPlus --ajustar-todo-el-brillo <-0.05|0.05|...>")
                print("  Ejemplo: --ajustar-todo-el-brillo -0.05   (bajar 5 % en todas)")
                return nil
            }
            return ["command": "ajustar_todo_el_brillo", "delta": delta]

        case "--brillo-mas":
            guard let display = args.first.flatMap(findDisplay(by:)) else {
                print("Uso: DisplayPlus --brillo-mas <pantalla|id>")
                return nil
            }
            return ["command": "brillo_mas", "displayID": Int(display.id)]

        case "--brillo-menos":
            guard let display = args.first.flatMap(findDisplay(by:)) else {
                print("Uso: DisplayPlus --brillo-menos <pantalla|id>")
                return nil
            }
            return ["command": "brillo_menos", "displayID": Int(display.id)]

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
            guard let display = findDisplay(by: args[0]) else {
                print("No se encontró la pantalla '\(args[0])'. Usa --list-displays.")
                return nil
            }
            return ["command": "set_dimming", "displayID": Int(display.id), "value": value]

        case "--set-all-dimming":
            guard let value = args.first.flatMap(Double.init) else {
                print("Uso: DisplayPlus --set-all-dimming <0..1>")
                return nil
            }
            return ["command": "set_all_dimming", "value": value]

        case "--toggle-blackout":
            guard let display = args.first.flatMap(findDisplay(by:)) else {
                print("Uso: DisplayPlus --toggle-blackout <pantalla|id>")
                return nil
            }
            return ["command": "toggle_blackout", "displayID": Int(display.id)]

        case "--set-all-blackout":
            guard let enabled = args.first.flatMap(Bool.init(_:)) else {
                print("Uso: DisplayPlus --set-all-blackout <true|false>")
                return nil
            }
            return ["command": "set_all_blackout", "enabled": enabled]

        case "--set-as-main":
            guard let display = args.first.flatMap(findDisplay(by:)) else {
                print("Uso: DisplayPlus --set-as-main <pantalla|id>")
                return nil
            }
            return ["command": "set_as_main", "displayID": Int(display.id)]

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
            if let delta = payload["delta"] as? Double,
               let reference = manager.displays.first {
                let target = max(0, min(1, reference.brightness + delta))
                manager.setAllBrightness(target)
            }
        case "brillo_mas":
            if let id = payload["displayID"] as? Int,
               let display = displayByID(id) {
                manager.setBrightness(display, max(0, min(1, display.brightness + 0.05)))
            }
        case "brillo_menos":
            if let id = payload["displayID"] as? Int,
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
        return NSWorkspace.shared.runningApplications.contains { app in
            app.bundleIdentifier == mainBundleID && app.processIdentifier != ownPID
        }
    }

    private func writePayload(_ payload: [String: Any]) {
        guard let data = try? JSONSerialization.data(withJSONObject: payload) else { return }
        try? data.write(to: commandFileURL, options: .atomic)
    }

    // MARK: - Salida por terminal

    private func printConfirmation(for command: String, payload: [String: Any]) {
        switch command {
        case "--set-brightness":
            if let id = payload["displayID"] as? Int,
               let value = payload["value"] as? Double,
               let display = findDisplay(by: String(id)) {
                printBrightnessResult(display: display, value: value, action: "establecido")
            } else if let value = payload["value"] as? Double {
                print("Brillo establecido a \(Int(value * 100))%")
            }
        case "--set-all-brightness":
            if let value = payload["value"] as? Double {
                print("Brillo de todas las pantallas establecido a \(Int(value * 100))%")
                printSoftwareWarning()
            }
        case "--ajustar-brillo":
            if let delta = payload["delta"] as? Double {
                print("Brillo ajustado \(signedPercent(delta))")
                printSoftwareWarning()
            }
        case "--ajustar-todo-el-brillo":
            if let delta = payload["delta"] as? Double {
                print("Brillo de todas las pantallas ajustó \(signedPercent(delta))")
                printSoftwareWarning()
            }
        case "--brillo-mas":
            print("Brillo subió 5 %")
            printSoftwareWarning()
        case "--brillo-menos":
            print("Brillo bajó 5 %")
            printSoftwareWarning()
        case "--todo-el-brillo-mas":
            print("Brillo de todas las pantallas subió 5 %")
            printSoftwareWarning()
        case "--todo-el-brillo-menos":
            print("Brillo de todas las pantallas bajó 5 %")
            printSoftwareWarning()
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
          --ajustar-brillo <pantalla> <delta>  Ajustar brillo relativo (p. ej. -0.05)
          --ajustar-todo-el-brillo <delta>     Ajustar brillo relativo en todas
          --brillo-mas <pantalla>              Subir brillo 5 % en una pantalla
          --brillo-menos <pantalla>            Bajar brillo 5 % en una pantalla
          --todo-el-brillo-mas                 Subir brillo 5 % en todas las pantallas
          --todo-el-brillo-menos               Bajar brillo 5 % en todas las pantallas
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
