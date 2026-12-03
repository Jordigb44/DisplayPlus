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

    /// Ejecuta el comando CLI indicado por los argumentos. Devuelve `true` si
    /// se reconoció y ejecutó un comando (la app debe terminar tras ello).
    func run(arguments: [String]) -> Bool {
        guard arguments.count > 1 else { return false }

        let command = arguments[1]
        let args = Array(arguments.dropFirst(2))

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

        case "--set-brightness":
            guard args.count >= 2,
                  let value = Double(args[1]),
                  let display = findDisplay(by: args[0]) else {
                print("Uso: DisplayPlus --set-brightness <pantalla|id> <0..1>")
                return true
            }
            DisplayManager.shared.setBrightness(display, value)
            print("Brillo de \(display.displayName) establecido a \(Int(value * 100))%")
            return true

        case "--set-all-brightness":
            guard args.count >= 1,
                  let value = Double(args[0]) else {
                print("Uso: DisplayPlus --set-all-brightness <0..1>")
                return true
            }
            DisplayManager.shared.setAllBrightness(value)
            print("Brillo de todas las pantallas establecido a \(Int(value * 100))%")
            return true

        case "--set-dimming":
            guard args.count >= 2,
                  let value = Double(args[1]),
                  let display = findDisplay(by: args[0]) else {
                print("Uso: DisplayPlus --set-dimming <pantalla|id> <0..1>")
                return true
            }
            DisplayManager.shared.setDimming(display, value)
            print("Atenuación de \(display.displayName) establecida a \(Int(value * 100))%")
            return true

        case "--set-all-dimming":
            guard args.count >= 1,
                  let value = Double(args[0]) else {
                print("Uso: DisplayPlus --set-all-dimming <0..1>")
                return true
            }
            DisplayManager.shared.setAllDimming(value)
            print("Atenuación de todas las pantallas establecida a \(Int(value * 100))%")
            return true

        case "--ajustar-brillo":
            guard args.count >= 2,
                  let delta = Double(args[1]),
                  let display = findDisplay(by: args[0]) else {
                print("Uso: DisplayPlus --ajustar-brillo <pantalla|id> <-0.05|0.05|...>")
                print("  Ejemplo: --ajustar-brillo \"PHL 243V7\" -0.05   (bajar 5 %)")
                return true
            }
            let next = max(0, min(1, display.brightness + delta))
            DisplayManager.shared.setBrightness(display, next)
            print("Brillo de \(display.displayName): \(Int(next * 100))% (ajustó \(Int(delta * 100)) %)")
            return true

        case "--ajustar-todo-el-brillo":
            guard args.count >= 1,
                  let delta = Double(args[0]) else {
                print("Uso: DisplayPlus --ajustar-todo-el-brillo <-0.05|0.05|...>")
                print("  Ejemplo: --ajustar-todo-el-brillo -0.05   (bajar 5 % en todas)")
                return true
            }
            for display in DisplayManager.shared.displays {
                let next = max(0, min(1, display.brightness + delta))
                DisplayManager.shared.setBrightness(display, next)
            }
            print("Brillo de todas las pantallas ajustó \(Int(delta * 100)) %")
            return true

        case "--brillo-mas":
            guard args.count >= 1,
                  let display = findDisplay(by: args[0]) else {
                print("Uso: DisplayPlus --brillo-mas <pantalla|id>")
                return true
            }
            let next = max(0, min(1, display.brightness + 0.05))
            DisplayManager.shared.setBrightness(display, next)
            print("Brillo de \(display.displayName): \(Int(next * 100))% (subió 5 %)")
            return true

        case "--brillo-menos":
            guard args.count >= 1,
                  let display = findDisplay(by: args[0]) else {
                print("Uso: DisplayPlus --brillo-menos <pantalla|id>")
                return true
            }
            let next = max(0, min(1, display.brightness - 0.05))
            DisplayManager.shared.setBrightness(display, next)
            print("Brillo de \(display.displayName): \(Int(next * 100))% (bajó 5 %)")
            return true

        case "--todo-el-brillo-mas":
            for display in DisplayManager.shared.displays {
                let next = max(0, min(1, display.brightness + 0.05))
                DisplayManager.shared.setBrightness(display, next)
            }
            print("Brillo de todas las pantallas subió 5 %")
            return true

        case "--todo-el-brillo-menos":
            for display in DisplayManager.shared.displays {
                let next = max(0, min(1, display.brightness - 0.05))
                DisplayManager.shared.setBrightness(display, next)
            }
            print("Brillo de todas las pantallas bajó 5 %")
            return true

        case "--toggle-blackout":
            guard args.count >= 1,
                  let display = findDisplay(by: args[0]) else {
                print("Uso: DisplayPlus --toggle-blackout <pantalla|id>")
                return true
            }
            DisplayManager.shared.toggleBlackout(display)
            print("Pantalla en negro de \(display.displayName): \(display.blackout)")
            return true

        case "--set-all-blackout":
            guard args.count >= 1,
                  let enabled = Bool(args[0]) else {
                print("Uso: DisplayPlus --set-all-blackout <true|false>")
                return true
            }
            DisplayManager.shared.setAllBlackout(enabled)
            print("Todas las pantallas en negro: \(enabled)")
            return true

        case "--set-as-main":
            guard args.count >= 1,
                  let display = findDisplay(by: args[0]) else {
                print("Uso: DisplayPlus --set-as-main <pantalla|id>")
                return true
            }
            DisplayManager.shared.setAsMain(display)
            print("\(display.displayName) asignada como pantalla principal")
            return true

        case "--refresh":
            DisplayManager.shared.refresh()
            print("Pantallas refrescadas")
            return true

        case "--sleep":
            DisplayManager.shared.sleepDisplays()
            print("Pantallas durmiendo")
            return true

        case "--diagnostics":
            print(DisplayManager.shared.diagnosticsText())
            return true

        default:
            print("Comando desconocido: \(command)")
            print("Usa 'DisplayPlus --help' para ver los comandos disponibles.")
            return true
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
