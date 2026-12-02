import Foundation
import CoreGraphics
import CDisplayShim

/// Low-level DDC/CI transport over IOAVService (Apple Silicon and supported Intel Macs).
final class DDCDevice: @unchecked Sendable {
    private static let chipAddress: UInt32 = 0x37
    private static let dataAddress: UInt32 = 0x51
    private static let readSeed: UInt8 = 0x6E
    private static let writeSeed: UInt8 = 0x6E ^ 0x51
    private static let replySeed: UInt8 = 0x50

    let handle: UnsafeMutableRawPointer
    let serviceID: UInt64?

    init?(displayID: CGDirectDisplayID) {
        guard let handle = DPAVServiceCreateForDisplay(displayID) else { return nil }
        self.handle = handle
        self.serviceID = nil
    }

    init?(serviceID: UInt64) {
        guard let handle = DPAVServiceCreateForServiceID(serviceID) else { return nil }
        self.handle = handle
        self.serviceID = serviceID
    }

    deinit {
        DPAVServiceRelease(handle)
    }

    // MARK: - Public VCP operations

    func readVCP(_ code: UInt8) -> DDCValue? {
        guard let reply = communicate(body: [code], replyLength: 11),
              reply.count >= 11,
              reply[0] == 0x6E else {
            return nil
        }
        let maximum = UInt16(reply[6]) << 8 | UInt16(reply[7])
        let current = UInt16(reply[8]) << 8 | UInt16(reply[9])
        guard maximum > 0 else { return nil }
        return DDCValue(current: current, max: maximum)
    }

    func writeVCP(_ code: UInt8, value: UInt16) -> Bool {
        communicate(body: [code, UInt8(value >> 8), UInt8(value & 0xFF)], replyLength: 0) != nil
    }

    // MARK: - Protocol

    private func communicate(body: [UInt8], replyLength: Int) -> [UInt8]? {
        var packet: [UInt8] = [UInt8(0x80 | (body.count + 1)), UInt8(body.count)] + body
        packet.append(0)
        let seed = body.count == 1 ? Self.readSeed : Self.writeSeed
        packet[packet.count - 1] = checksum(seed, packet[0..<(packet.count - 1)])

        var reply = [UInt8](repeating: 0, count: max(replyLength, 0))

        for _ in 0..<5 {
            var wrote = false
            for _ in 0..<2 {
                usleep(10_000)
                let result = packet.withUnsafeBytes { buffer in
                    DPAVServiceWriteI2C(handle, Self.chipAddress, Self.dataAddress,
                                        buffer.baseAddress, UInt32(packet.count))
                }
                wrote = (result == 0)
            }

            if replyLength == 0 {
                if wrote { return [] }
                usleep(20_000)
                continue
            }

            usleep(50_000)
            let readResult = reply.withUnsafeMutableBytes { buffer in
                DPAVServiceReadI2C(handle, Self.chipAddress, 0,
                                   buffer.baseAddress, UInt32(replyLength))
            }
            if readResult == 0,
               let last = reply.last,
               last == checksum(Self.replySeed, reply[0..<(reply.count - 1)]) {
                return reply
            }
            usleep(20_000)
        }
        return nil
    }

    private func checksum(_ seed: UInt8, _ bytes: ArraySlice<UInt8>) -> UInt8 {
        var value = seed
        for byte in bytes { value ^= byte }
        return value
    }

    // MARK: - Discovery

    static func availableServices() -> [DDCServiceInfo] {
        guard let raw = DPCopyDDCServices() else { return [] }
        let array = raw.takeRetainedValue() as NSArray
        var result: [DDCServiceInfo] = []
        for case let dictionary as NSDictionary in array {
            guard let id = dictionary["id"] as? NSNumber else { continue }
            result.append(DDCServiceInfo(
                id: id.uint64Value,
                name: dictionary["name"] as? String ?? "DCPAVServiceProxy",
                location: dictionary["location"] as? String ?? "",
                path: dictionary["path"] as? String ?? "",
                productName: dictionary["productName"] as? String ?? "",
                manufacturer: dictionary["manufacturer"] as? String ?? "",
                serial: dictionary["serial"] as? String ?? "",
                serialNumber: (dictionary["serialNumber"] as? NSNumber)?.int64Value,
                edid: dictionary["edid"] as? String ?? ""
            ))
        }
        return result.sorted {
            if $0.location != $1.location { return $0.location < $1.location }
            return $0.displayName.localizedStandardCompare($1.displayName) == .orderedAscending
        }
    }
}
