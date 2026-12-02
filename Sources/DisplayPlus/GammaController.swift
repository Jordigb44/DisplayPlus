import Foundation
import CoreGraphics

/// Applies a warm color temperature through the display gamma tables.
/// Original tables are saved and restored when warmth returns to zero or the app quits.
final class GammaController {
    static let shared = GammaController()

    private struct OriginalTables {
        var red: [CGGammaValue]
        var green: [CGGammaValue]
        var blue: [CGGammaValue]
    }

    private var originals: [CGDirectDisplayID: OriginalTables] = [:]
    private var applied: Set<CGDirectDisplayID> = []

    func setWarmth(_ warmth: Double, for displayID: CGDirectDisplayID) {
        let value = min(1, max(0, warmth))

        if value < 0.005 {
            restore(displayID)
            return
        }

        let tables = originalTables(for: displayID)
        guard let tables, !tables.red.isEmpty else { return }

        var red = tables.red
        var green = tables.green
        var blue = tables.blue

        let amount = CGGammaValue(value)
        for index in red.indices {
            red[index] = Swift.min(1, Swift.max(0, red[index] * (1.0 + 0.10 * amount)))
            green[index] = Swift.min(1, Swift.max(0, green[index] * (1.0 - 0.03 * amount)))
            blue[index] = Swift.min(1, Swift.max(0, blue[index] * (1.0 - 0.55 * amount)))
        }

        let count = UInt32(red.count)
        if CGSetDisplayTransferByTable(displayID, count, red, green, blue) == .success {
            applied.insert(displayID)
        }
    }

    func refresh(with displays: [DisplayState]) {
        restoreAll()
        for display in displays where display.warmth >= 0.005 {
            setWarmth(display.warmth, for: display.id)
        }
    }

    func restoreAll() {
        for displayID in originals.keys {
            restore(displayID)
        }
        originals.removeAll()
        applied.removeAll()
    }

    private func restore(_ displayID: CGDirectDisplayID) {
        guard let tables = originals[displayID], !tables.red.isEmpty else { return }
        _ = CGSetDisplayTransferByTable(
            displayID,
            UInt32(tables.red.count),
            tables.red,
            tables.green,
            tables.blue
        )
        applied.remove(displayID)
    }

    private func originalTables(for displayID: CGDirectDisplayID) -> OriginalTables? {
        if let existing = originals[displayID] {
            return existing
        }

        var red = [CGGammaValue](repeating: 0, count: 256)
        var green = [CGGammaValue](repeating: 0, count: 256)
        var blue = [CGGammaValue](repeating: 0, count: 256)
        var sampleCount: UInt32 = 0

        let result = CGGetDisplayTransferByTable(displayID, 256, &red, &green, &blue, &sampleCount)
        guard result == .success && sampleCount > 0 else {
            // Without a reliable original table we cannot restore the display
            // afterwards, so leave the gamma untouched instead of guessing.
            return nil
        }

        let count = Int(sampleCount)
        let tables = OriginalTables(
            red: Array(red.prefix(count)),
            green: Array(green.prefix(count)),
            blue: Array(blue.prefix(count))
        )
        originals[displayID] = tables
        return tables
    }
}
