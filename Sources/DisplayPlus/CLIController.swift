import AppKit
import CoreGraphics
import Foundation

/// Controlador de línea de comandos para Display+.
///
/// Cuando se pasa algún argumento de CLI, la app aplica el cambio directamente
/// (creando sus propias capas de atenuación si es control por software) y
/// termina sin abrir la interfaz gráfica.
@MainActor
final class CLIController {
    static let shared = CLIController()

    private init() {}

    /// Ejecuta el comando CLI indicado por los argumentos.
    /// Devuelve `true` si se reconoció y ejecutó un comando.
    func run(arguments: [String]) -> Bool {
        guard arguments.count > 1 else { return false }

        let command = arguments[1]
        let args = Array(arguments.dropFirst(2))
        var userInfo: [String: Any] = ["command": command]

        switch command {
        // MARK: - Información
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

        // MARK: - Brillo
        case "--set-brightness":
            if args.count >= 2,
               let value = Double(args[1]),
               let display = findDisplay(by: args[0]) {
                DisplayManager.shared.setBrightness(display, value)
                printBrightnessResult(display: display, value: value, action: "establecido")
            } else {
                print("Uso: DisplayPlus --set-brightness <pantalla|id> <0..1>")
            }

        case "--set-all-brightness":
            if args.count >= 1, let value = Double(args[0]) {
                DisplayManager.shared.setAllBrightness(value)
                for display in DisplayManager.shared.displays {
                    printBrightnessResult(display: display, value: value, action: "establecido")
                }
            } else {
                print("Uso: DisplayPlus --set-all-brightness <0..1>")
            }

        case "--ajustar-brillo":
            if args.count >= 2,
               let delta = Double(args[1]),
               let display = findDisplay(by: args[0]) {
                let next = max(0, min(1, display.brightness + delta))
                DisplayManager.shared.setBrightness(display, next)
                printBrightnessResult(display: display, value: next, action: "ajustó \(Int(delta * 100)) %")
            } else {
                print("Uso: DisplayPlus --ajustar-brillo <pantalla|id> <-0.05|0.05|...>")
                print("  Ejemplo: --ajustar-brillo \"PHL 243V7\" -0.05   (bajar 5 %)")
            }

        case "--ajustar-todo-el-brillo":
            if args.count >= 1, let delta = Double(args[0]) {
                for display in DisplayManager.shared.displays {
                    let next = max(0, min(1, display.brightness + delta))
                    DisplayManager.shared.setBrightness(display, next)
                }
                print("Brillo de todas las pantallas ajustó \(Int(delta * 100)) %")
                if DisplayManager.shared.displays.allSatisfy({ $0.brightnessKind == .software }) {
                    print("⚠️  Control por SOFTWARE: usa una capa de atenuación sobre la pantalla.")
                }
            } else {
                print("Uso: DisplayPlus --ajustar-todo-el-brillo <-0.05|0.05|...>")
                print("  Ejemplo: --ajustar-todo-el-brillo -0.05   (bajar 5 % en todas)")
            }

        case "--brillo-mas":
            if args.count >= 1, let display = findDisplay(by: args[0]) {
                let next = max(0, min(1, display.brightness + 0.05))
                DisplayManager.shared.setBrightness(display, next)
                printBrightnessResult(display: display, value: next, action: "subió 5 %")
            } else {
                print("Uso: DisplayPlus --brillo-mas <pantalla|id>")
            }

        case "--brillo-menos":
            if args.count >= 1, let display = findDisplay(by: args[0]) {
                let next = max(0, min(1, display.brightness - 0.05))
                DisplayManager.shared.setBrightness(display, next)
                printBrightnessResult(display: display, value: next, action: "bajó 5 %")
            } else {
                print("Uso: DisplayPlus --brillo-menos <pantalla|id>")
            }

        case "--todo-el-brillo-mas":
            for display in DisplayManager.shared.displays {
                let next = max(0, min(1, display.brightness + 0.05))
                DisplayManager.shared.setBrightness(display, next)
            }
            print("Brillo de todas las pantallas subió 5 %")
            if DisplayManager.shared.displays.allSatisfy({ $0.brightnessKind == .software }) {
                print("⚠️  Control por SOFTWARE: usa una capa de atenuación sobre la pantalla.")
            }

        case "--todo-el-brillo-menos":
            for display in DisplayManager.shared.displays {
                let next = max(0, min(1, display.brightness - 0.05))
                DisplayManager.shared.setBrightness(display, next)
            }
            print("Brillo de todas las pantallas bajó 5 %")
            if DisplayManager.shared.displays.allSatisfy({ $0.brightnessKind == .software }) {
                print("⚠️  Control por SOFTWARE: usa una capa de atenuación sobre la pantalla.")
            }

        // MARK: - Dimming
        case "--set-dimming":
            if args.count >= 2,
               let value = Double(args[1]),
               let display = findDisplay(by: args[0]) {
                DisplayManager.shared.setDimming(display, value)
                print("Atenuación de \(display.displayName) establecida a \(Int(value * 100))%")
            } else {
                print("Uso: DisplayPlus --set-dimming <pantalla|id> <0..1>")
            }

        case "--set-all-dimming":
            if args.count >= 1, let value = Double(args[0]) {
                DisplayManager.shared.setAllDimming(value)
                print("Atenuación de todas las pantallas establecida a \(Int(value * 100))%")
            } else {
                print("Uso: DisplayPlus --set-all-dimming <0..1>")
            }

        // MARK: - Pantalla en negro
        case "--toggle-blackout":
            if args.count >= 1, let display = findDisplay(by: args[0]) {
                DisplayManager.shared.toggleBlackout(display)
                print("Pantalla en negro de \(display.displayName): \(display.blackout)")
            } else {
                print("Uso: DisplayPlus --toggle-blackout <pantalla|id>")
            }

        case "--set-all-blackout":
            if args.count >= 1,
               let enabled = Bool(args[0]) {
                DisplayManager.shared.setAllBlackout(enabled)
                print("Todas las pantallas en negro: \(enabled)")
            } else {
                print("Uso: DisplayPlus --set-all-blackout <true|false>")
            }

        // MARK: - Pantalla principal
        case "--set-as-main":
            if args.count >= 1, let display = findDisplay(by: args[0]) {
                DisplayManager.shared.setAsMain(display)
                print("\(display.displayName) asignada como pantalla principal")
            } else {
                print("Uso: DisplayPlus --set-as-main <pantalla|id>")
            }

        // MARK: - Sistema
        case "--refresh":
            DisplayManager.shared.refresh()
            print("Pantallas refrescadas")

        case "--sleep":
            DisplayManager.shared.sleepDisplays()
            print("Pantallas durmiendo")

        default:
            print("Comando desconocido: \(command)")
            print("Usa 'DisplayPlus --help' para ver los comandos disponibles.")
        }

        // Escribir el comando a un archivo para que la instancia en ejecución lo aplique.
        let fileURL = URL(fileURLWithPath: "/tmp/DisplayPlusCLICommand.json")
        if let jsonData = try? JSONSerialization.data(withJSONObject: userInfo) {
            try? jsonData.write(to: fileURL)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
            exit(0)
        }
        RunLoop.main.run()
        return true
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

        // Búsqueda por ID numérico
        if let id = UInt32(identifier),
           let display = displays.first(where: { $0.id == id }) {
            return display
        }

        // Búsqueda por nombre (exacto o contiene)
        if let display = displays.first(where: {
            $0.displayName.localizedCaseInsensitiveCompare(identifier) == .orderedSame
        }) {
            return display
        }
        if let display = displays.first(where: {
            $0.displayName.localizedCaseInsensitiveContains(identifier)
        }) {
            return display
        }

        return nil
    }

    // MARK: - Helpers

    private func printBrightnessResult(display: DisplayState, value: Double, action: String) {
        let pct = Int(value * 100)
        if display.brightnessKind == .software {
            print("⚠️  Brillo de \(display.displayName): \(pct)% (\(action)) — control por SOFTWARE (capa de atenuación, no brillo del hardware)")
        } else {
            print("Brillo de \(display.displayName): \(pct)% (\(action)) — \(display.brightnessKind.label)")
        }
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
