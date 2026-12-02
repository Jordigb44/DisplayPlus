import Foundation
import CoreGraphics

final class DisplayState: ObservableObject, Identifiable {
    let id: CGDirectDisplayID
    let key: String
    let name: String
    let isBuiltIn: Bool
    let vendor: UInt32
    let model: UInt32
    let serial: UInt32
    var bounds: CGRect

    /// Renombramiento del usuario; cuando es nil se usa el nombre detectado.
    @Published var customName: String?

    @Published var isMain: Bool
    @Published var isMirrored: Bool
    @Published var modes: [DisplayModeInfo]
    @Published var currentModeID: String?
    @Published var ddcServiceID: UInt64?
    @Published var ddcAvailable = false
    @Published var ddcStatus: String?
    @Published var brightness: Double = 1
    @Published var brightnessKind: BrightnessKind = .software
    @Published var contrast: Double = 0.5
    @Published var contrastSupported = false
    @Published var volume: Double = 0.5
    @Published var volumeSupported = false
    @Published var input: UInt16?
    @Published var inputSupported = false
    @Published var dimming: Double = 0
    @Published var warmth: Double = 0
    @Published var blackout = false
    @Published var brightnessMax: UInt16 = 100
    @Published var contrastMax: UInt16 = 100
    @Published var volumeMax: UInt16 = 100
    @Published var isBusy = false

    init(id: CGDirectDisplayID,
         key: String,
         name: String,
         isBuiltIn: Bool,
         vendor: UInt32,
         model: UInt32,
         serial: UInt32,
         bounds: CGRect,
         isMain: Bool,
         isMirrored: Bool,
         modes: [DisplayModeInfo],
         currentModeID: String?,
         ddcServiceID: UInt64?) {
        self.id = id
        self.key = key
        self.name = name
        self.isBuiltIn = isBuiltIn
        self.vendor = vendor
        self.model = model
        self.serial = serial
        self.bounds = bounds
        self.isMain = isMain
        self.isMirrored = isMirrored
        self.modes = modes
        self.currentModeID = currentModeID
        self.ddcServiceID = ddcServiceID
    }

    var currentMode: DisplayModeInfo? {
        modes.first { $0.id == currentModeID }
    }

    /// Nombre visible para el usuario: personalizado o detectado del sistema.
    var displayName: String { customName ?? name }

    var modeSummary: String {
        if let mode = currentMode {
            return mode.label
        }
        return "\(CGDisplayPixelsWide(id)) × \(CGDisplayPixelsHigh(id))"
    }

    var pixelSummary: String {
        "\(CGDisplayPixelsWide(id)) × \(CGDisplayPixelsHigh(id)) px"
    }

    var overlayAlpha: Double {
        if blackout { return 1.0 }
        guard brightnessKind == .software else {
            return min(0.97, max(0, dimming))
        }
        let brightnessDim = (1.0 - brightness) * 0.85
        let combined = 1.0 - (1.0 - dimming) * (1.0 - brightnessDim)
        return min(0.97, max(0, combined))
    }

    var brightnessPercent: Int {
        Int((brightness * 100).rounded())
    }

    var ddcBadgeText: String {
        if ddcAvailable { return "DDC" }
        if brightnessKind == .displayServices { return "Sistema" }
        return "Software"
    }

    var resolutionBadgeText: String {
        if let mode = currentMode, mode.isHiDPI { return "HiDPI" }
        return "\(CGDisplayPixelsWide(id))×\(CGDisplayPixelsHigh(id))"
    }

    var diagnosticLine: String {
        var parts = [
            "id=\(id)",
            "key=\(key)",
            "nombre=\(name)",
            isMain ? "principal" : "",
            isBuiltIn ? "integrada" : "externa",
            isMirrored ? "espejo" : "",
            "modo=\(modeSummary)",
            "brillo=\(brightnessPercent)% (\(brightnessKind.label))",
            "ddc=\(ddcAvailable ? "sí" : "no")"
        ]
        if let ddcStatus { parts.append("estado=\(ddcStatus)") }
        return parts.filter { !$0.isEmpty }.joined(separator: " | ")
    }
}
