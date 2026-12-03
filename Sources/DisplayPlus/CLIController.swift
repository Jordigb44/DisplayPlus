import AppKit
import CoreGraphics
import Foundation

/// Controlador de línea de comandos para Display+.
///
/// Cuando se pasa algún argumento de CLI al lanzamiento, la app ejecuta la
/// acción solicitada y termina sin abrir la interfaz gráfica.
@MainActor
final class CLIController {
    static let shared = CLIController()

    private init() {}

    /// Ejecuta el comando CLI indicado por los argumentos.
    /// Devuelve `true` si se reconoció y ejecutó un comando (la app debe
    /// terminar tras ello), `false` si no hay argumentos de CLI.
    func run(arguments: [String]) -> Bool {
        guard arguments.count > 1 else { return false }

        let command = arguments[1]
        let args = Array(arguments.dropFirst(2))

        switch command {
        // MARK: - Información
        case "--help", "-h":
            printHelp()

        case "--status", "-s":
            printStatus()

        case "--list-displays", "-l":
            printDisplays()

        // MARK: - Brillo
        case "--set-brightness":
            if args.count >= 2,
               let value = Double(args[1]),
               let display = findDisplay(by: args[0]) {
                DisplayManager.shared.setBrightness(display, value)
                print("Brillo de \(display.displayName) establecido a \(Int(value * 100))%")
            } else {
                print("Uso: DisplayPlus --set-brightness <pantalla|id> <0..1>")
            }

        case "--set-all-brightness":
            if args.count >= 1, let value = Double(args[0]) {
                DisplayManager.shared.setAllBrightness(value)
                print("Brillo de todas las pantallas establecido a \(Int(value * 100))%")
            } else {
                print("Uso: DisplayPlus --set-all-brightness <0..1>")
            }

        case "--ajustar-brillo":
            if args.count >= 2,
               let delta = Double(args[1]),
               let display = findDisplay(by: args[0]) {
                let next = max(0, min(1, display.brightness + delta))
                DisplayManager.shared.setBrightness(display, next)
                print("Brillo de \(display.displayName): \(Int(next * 100))% (ajustó \(Int(delta * 100)) %)")
            } else {
                print("Uso: DisplayPlus --ajustar-brillo <pantalla|id> <-0.05|0.05|...>")
            }

        case "--ajustar-todo-el-brillo":
            if args.count >= 1, let delta = Double(args[0]) {
                for display in DisplayManager.shared.displays {
                    let next = max(0, min(1, display.brightness + delta))
                    DisplayManager.shared.setBrightness(display, next)
                }
                print("Brillo de todas las pantallas ajustó \(Int(delta * 100)) %")
            } else {
                print("Uso: DisplayPlus --ajustar-todo-el-brillo <-0.05|0.05|...>")
            }

        case "--brillo-mas":
            if args.count >= 1, let display = findDisplay(by: args[0]) {
                let next = max(0, min(1, display.brightness + 0.05))
                DisplayManager.shared.setBrightness(display, next)
                print("Brillo de \(display.displayName): \(Int(next * 100))% (subió 5 %)")
            } else {
                print("Uso: DisplayPlus --brillo-mas <pantalla|id>")
            }

        case "--brillo-menos":
            if args.count >= 1, let display = findDisplay(by: args[0]) {
                let next = max(0, min(1, display.brightness - 0.05))
                DisplayManager.shared.setBrightness(display, next)
                print("Brillo de \(display.displayName): \(Int(next * 100))% (bajó 5 %)")
            } else {
                print("Uso: DisplayPlus --brillo-menos <pantalla|id>")
            }

        case "--todo-el-brillo-mas":
            for display in DisplayManager.shared.displays {
                let next = max(0, min(1, display.brightness + 0.05))
                DisplayManager.shared.setBrightness(display, next)
            }
            print("Brillo de todas las pantallas subió 5 %")

        case "--todo-el-brillo-menos":
            for display in DisplayManager.shared.displays {
                let next = max(0, min(1, display.brightness - 0.05))
                DisplayManager.shared.setBrightness(display, next)
            }
            print("Brillo de todas las pantallas bajó 5 %")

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

        case "--diagnostics":
            print(DisplayManager.shared.diagnosticsText())

        default:
            print("Comando desconocido: \(command)")
            print("Usa 'DisplayPlus --help' para ver los comandos disponibles.")
        }

        // Terminar el proceso inmediatamente para que no se abra la UI.
        exit(0)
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
