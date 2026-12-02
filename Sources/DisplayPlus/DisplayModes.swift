import Foundation
import CoreGraphics
import CDisplayShim

enum DisplayModeError: LocalizedError {
    case beginFailed(CGError)
    case configureFailed(CGError)
    case completeFailed(CGError)

    var errorDescription: String? {
        switch self {
        case .beginFailed(let code):
            return "No se pudo iniciar la configuración de pantalla (error \(code.rawValue))."
        case .configureFailed(let code):
            return "No se pudo aplicar el modo seleccionado (error \(code.rawValue))."
        case .completeFailed(let code):
            return "macOS rechazó la nueva configuración (error \(code.rawValue))."
        }
    }
}

enum DisplayModes {
    static func info(for mode: CGDisplayMode) -> DisplayModeInfo {
        let width = mode.width
        let height = mode.height
        let pixelWidth = mode.pixelWidth
        let pixelHeight = mode.pixelHeight
        let refresh = mode.refreshRate
        let isHiDPI = pixelWidth >= width * 2 && pixelHeight >= height * 2
        return DisplayModeInfo(
            id: String(format: "%dx%d@%dx%d-%.2f", width, height, pixelWidth, pixelHeight, refresh),
            width: width,
            height: height,
            pixelWidth: pixelWidth,
            pixelHeight: pixelHeight,
            refreshRate: refresh,
            isHiDPI: isHiDPI,
            mode: mode
        )
    }

    static func all(for displayID: CGDirectDisplayID) -> [DisplayModeInfo] {
        guard let modes = CGDisplayCopyAllDisplayModes(displayID, nil) as? [CGDisplayMode] else {
            return []
        }

        var seen = Set<String>()
        var result: [DisplayModeInfo] = []

        for mode in modes {
            let info = info(for: mode)
            guard !seen.contains(info.id) else { continue }
            seen.insert(info.id)
            result.append(info)
        }

        return result.sorted { lhs, rhs in
            if lhs.width != rhs.width { return lhs.width > rhs.width }
            if lhs.height != rhs.height { return lhs.height > rhs.height }
            if lhs.isHiDPI != rhs.isHiDPI { return lhs.isHiDPI && !rhs.isHiDPI }
            return lhs.refreshRate > rhs.refreshRate
        }
    }

    static func current(for displayID: CGDirectDisplayID) -> CGDisplayMode? {
        CGDisplayCopyDisplayMode(displayID)
    }

    static func currentInfo(for displayID: CGDirectDisplayID, in modes: [DisplayModeInfo]) -> DisplayModeInfo? {
        guard let mode = current(for: displayID) else { return nil }
        return modes.first { $0.matches(mode) }
    }

    static func set(_ mode: CGDisplayMode, for displayID: CGDirectDisplayID) throws {
        let permanent = apply(mode, for: displayID, options: .permanently)
        if permanent == .success { return }

        // Some displays/adapters reject permanent changes but accept them for
        // the current session. Retry with a fresh configuration.
        let session = apply(mode, for: displayID, options: .forSession)
        guard session == .success else {
            throw DisplayModeError.completeFailed(session == .success ? permanent : session)
        }
    }

    private static func apply(_ mode: CGDisplayMode,
                              for displayID: CGDirectDisplayID,
                              options: CGConfigureOption) -> CGError {
        var configuration: CGDisplayConfigRef?
        let begin = CGBeginDisplayConfiguration(&configuration)
        guard begin == .success, let configuration else {
            return begin
        }

        let configure = CGConfigureDisplayWithDisplayMode(configuration, displayID, mode, nil)
        guard configure == .success else {
            CGCancelDisplayConfiguration(configuration)
            return configure
        }

        let complete = CGCompleteDisplayConfiguration(configuration, options)
        if complete != .success {
            CGCancelDisplayConfiguration(configuration)
        }
        return complete
    }
}

enum SystemBrightness {
    static func get(_ displayID: CGDirectDisplayID) -> Double? {
        var value: Float = 0
        guard DPDisplayServicesGetBrightness(displayID, &value) else { return nil }
        return Double(value)
    }

    static func set(_ displayID: CGDirectDisplayID, value: Double) -> Bool {
        DPDisplayServicesSetBrightness(displayID, Float(min(1, max(0, value))))
    }

    static func canChange(_ displayID: CGDirectDisplayID) -> Bool {
        DPDisplayServicesCanChangeBrightness(displayID)
    }
}
