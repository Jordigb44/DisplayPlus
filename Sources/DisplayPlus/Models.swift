import Foundation
import CoreGraphics

// MARK: - Modes

struct DisplayModeInfo: Identifiable {
    let id: String
    let width: Int
    let height: Int
    let pixelWidth: Int
    let pixelHeight: Int
    let refreshRate: Double
    let isHiDPI: Bool
    let mode: CGDisplayMode

    var label: String {
        var text = "\(width) × \(height)"
        if refreshRate > 0 {
            text += String(format: " · %.0f Hz", refreshRate)
        }
        if isHiDPI {
            text += " · HiDPI"
        }
        return text
    }

    var pixelLabel: String {
        "\(pixelWidth) × \(pixelHeight) px"
    }

    func matches(_ other: CGDisplayMode) -> Bool {
        width == other.width &&
        height == other.height &&
        pixelWidth == other.pixelWidth &&
        pixelHeight == other.pixelHeight &&
        abs(refreshRate - other.refreshRate) < 0.5
    }

    func matches(_ other: PresetMode) -> Bool {
        width == other.width &&
        height == other.height &&
        pixelWidth == other.pixelWidth &&
        pixelHeight == other.pixelHeight &&
        abs(refreshRate - other.refreshRate) < 0.5
    }
}

// MARK: - DDC

struct DDCValue {
    let current: UInt16
    let max: UInt16

    var normalized: Double {
        guard max > 0 else { return 0 }
        let ratio = Double(current) / Double(max)
        return Swift.min(1, Swift.max(0, ratio))
    }
}

struct DDCServiceInfo: Identifiable, Hashable {
    let id: UInt64
    let name: String
    let location: String
    let path: String
    let productName: String
    let manufacturer: String
    let serial: String
    let serialNumber: Int64?
    let edid: String

    var displayName: String {
        if !productName.isEmpty { return productName }
        if !manufacturer.isEmpty { return manufacturer }
        return "Servicio DDC \(id)"
    }

    var detail: String {
        var parts: [String] = []
        if !location.isEmpty { parts.append(location) }
        if let serialNumber { parts.append("S/N \(serialNumber)") }
        if !edid.isEmpty { parts.append(String(edid.prefix(16)) + "…") }
        return parts.joined(separator: " · ")
    }
}

enum InputSource: UInt16, CaseIterable, Identifiable {
    case vga = 0x01
    case dvi = 0x03
    case displayPort1 = 0x0F
    case displayPort2 = 0x10
    case hdmi1 = 0x11
    case hdmi2 = 0x12
    case hdmi3 = 0x13
    case usbC = 0x19

    var id: UInt16 { rawValue }

    var label: String {
        switch self {
        case .vga: return "VGA"
        case .dvi: return "DVI"
        case .displayPort1: return "DisplayPort 1"
        case .displayPort2: return "DisplayPort 2"
        case .hdmi1: return "HDMI 1"
        case .hdmi2: return "HDMI 2"
        case .hdmi3: return "HDMI 3"
        case .usbC: return "USB-C"
        }
    }

    static func label(for value: UInt16) -> String {
        InputSource(rawValue: value)?.label ?? String(format: "Entrada 0x%02X", value)
    }
}

// MARK: - Brightness

enum BrightnessKind {
    case ddc
    case displayServices
    case software

    var label: String {
        switch self {
        case .ddc: return "DDC"
        case .displayServices: return "Sistema"
        case .software: return "Software"
        }
    }

    var isHardware: Bool {
        self != .software
    }
}

// MARK: - Presets

struct PresetMode: Codable, Hashable {
    let width: Int
    let height: Int
    let pixelWidth: Int
    let pixelHeight: Int
    let refreshRate: Double
}

struct PresetEntry: Codable, Identifiable {
    var id: String { displayKey }

    let displayKey: String
    let name: String
    let brightness: Double
    let contrast: Double
    let volume: Double
    let input: UInt16?
    let dimming: Double
    let warmth: Double
    let blackout: Bool
    let mode: PresetMode?
}

struct DisplayPreset: Codable, Identifiable, Hashable {
    let id: UUID
    var name: String
    var createdAt: Date
    var entries: [PresetEntry]

    static func == (lhs: DisplayPreset, rhs: DisplayPreset) -> Bool { lhs.id == rhs.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

// MARK: - Session

struct SoftwareSession: Codable {
    var dimming: Double
    var warmth: Double
    var blackout: Bool
    var softwareBrightness: Double?
}

// MARK: - Diagnostics

struct DisplayDiagnosticLine: Identifiable {
    let id = UUID()
    let text: String
}
