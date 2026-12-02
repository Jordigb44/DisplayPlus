import Foundation
import CoreGraphics

/// Serialized DDC engine. All I2C traffic happens on a private queue.
final class DDCEngine: @unchecked Sendable {
    struct ProbeRequest {
        let displayID: CGDirectDisplayID
        let displayName: String
        let displaySerial: UInt32
        let isBuiltIn: Bool
        let serviceID: UInt64?
    }

    struct ProbeResult {
        let deviceFound: Bool
        let brightness: DDCValue?
        let contrast: DDCValue?
        let volume: DDCValue?
        let input: DDCValue?
        let serviceID: UInt64?
        let note: String?
    }

    private struct PendingWrite {
        let displayID: CGDirectDisplayID
        let code: UInt8
        let value: UInt16
    }

    private let queue = DispatchQueue(label: "pro.displayplus.ddc", qos: .userInitiated)
    private var devices: [CGDirectDisplayID: DDCDevice] = [:]
    private var pending: [String: PendingWrite] = [:]
    private var flushScheduled = false

    var onWriteFailure: ((CGDirectDisplayID, UInt8) -> Void)?

    func scan(requests: [ProbeRequest],
              completion: @escaping ([CGDirectDisplayID: ProbeResult], [DDCServiceInfo]) -> Void) {
        queue.async { [weak self] in
            guard let self else { return }

            let services = DDCDevice.availableServices()
            self.devices.removeAll()

            var results: [CGDirectDisplayID: ProbeResult] = [:]
            let external = requests.filter { !$0.isBuiltIn }
            // Internal panels can expose their own proxy; only external (or
            // location-less) services are candidates for external displays.
            var available = services.filter { $0.location.isEmpty || $0.location == "External" }
            var assignments: [CGDirectDisplayID: UInt64] = [:]

            // 1. Respect manual assignments made by the user.
            for request in external {
                guard let serviceID = request.serviceID,
                      let index = available.firstIndex(where: { $0.id == serviceID }) else { continue }
                assignments[request.displayID] = serviceID
                available.remove(at: index)
            }

            // 2. Match by product name and serial number.
            struct Candidate {
                let displayID: CGDirectDisplayID
                let serviceID: UInt64
                let score: Int
            }

            var candidates: [Candidate] = []
            for request in external where assignments[request.displayID] == nil {
                for service in available {
                    let score = Self.matchScore(for: request, service: service)
                    if score > 0 {
                        candidates.append(Candidate(
                            displayID: request.displayID,
                            serviceID: service.id,
                            score: score
                        ))
                    }
                }
            }
            candidates.sort {
                if $0.score != $1.score { return $0.score > $1.score }
                if $0.displayID != $1.displayID { return $0.displayID < $1.displayID }
                return $0.serviceID < $1.serviceID
            }
            for candidate in candidates {
                guard assignments[candidate.displayID] == nil,
                      available.contains(where: { $0.id == candidate.serviceID }) else { continue }
                assignments[candidate.displayID] = candidate.serviceID
                available.removeAll { $0.id == candidate.serviceID }
            }

            // 3. If the counts still match, pair displays and services in a stable order.
            let unmapped = external.filter { assignments[$0.displayID] == nil }
            if !unmapped.isEmpty && unmapped.count == available.count {
                let sortedDisplays = unmapped.sorted { $0.displayID < $1.displayID }
                let sortedServices = available.sorted {
                    if $0.location != $1.location { return $0.location < $1.location }
                    return $0.displayName.localizedStandardCompare($1.displayName) == .orderedAscending
                }
                for (display, service) in zip(sortedDisplays, sortedServices) {
                    assignments[display.displayID] = service.id
                }
                available.removeAll()
            }

            for request in external {
                var device: DDCDevice?
                var usedServiceID: UInt64?

                if let serviceID = assignments[request.displayID] ?? request.serviceID {
                    if let created = DDCDevice(serviceID: serviceID) {
                        device = created
                        usedServiceID = serviceID
                    }
                }
                if device == nil {
                    device = DDCDevice(displayID: request.displayID)
                }

                guard let device else {
                    results[request.displayID] = ProbeResult(
                        deviceFound: false,
                        brightness: nil, contrast: nil, volume: nil, input: nil,
                        serviceID: nil,
                        note: services.isEmpty ? "No se encontraron servicios DDC" : "Sin servicio DDC asociado"
                    )
                    continue
                }

                self.devices[request.displayID] = device
                let brightness = device.readVCP(0x10)

                var contrast: DDCValue?
                var volume: DDCValue?
                var input: DDCValue?
                if brightness != nil {
                    contrast = device.readVCP(0x12)
                    volume = device.readVCP(0x62)
                    input = device.readVCP(0x60)
                }

                results[request.displayID] = ProbeResult(
                    deviceFound: true,
                    brightness: brightness,
                    contrast: contrast,
                    volume: volume,
                    input: input,
                    serviceID: usedServiceID,
                    note: brightness == nil ? "DDC disponible, sin lectura de brillo" : nil
                )
            }

            DispatchQueue.main.async {
                completion(results, services)
            }
        }
    }

    private static func matchScore(for request: ProbeRequest, service: DDCServiceInfo) -> Int {
        var score = 0
        let displayName = request.displayName.lowercased()
        let productName = service.productName.lowercased()

        if !productName.isEmpty && !displayName.isEmpty {
            if productName == displayName {
                score += 4
            } else if productName.contains(displayName) || displayName.contains(productName) {
                score += 2
            }
        }

        if let serial = service.serialNumber, serial != 0,
           request.displaySerial != 0,
           Int64(request.displaySerial) == serial {
            score += 6
        } else if !service.serial.isEmpty,
                  service.serial == String(request.displaySerial) {
            score += 2
        }

        return score
    }

    func write(displayID: CGDirectDisplayID, code: UInt8, value: UInt16) {
        queue.async { [weak self] in
            guard let self else { return }
            let key = "\(displayID)-\(code)"
            self.pending[key] = PendingWrite(displayID: displayID, code: code, value: value)
            guard !self.flushScheduled else { return }
            self.flushScheduled = true
            self.queue.asyncAfter(deadline: .now() + 0.10) { [weak self] in
                self?.flush()
            }
        }
    }

    private func flush() {
        flushScheduled = false
        let writes = pending.values
        pending.removeAll()

        for write in writes {
            guard let device = devices[write.displayID] else { continue }
            let success = device.writeVCP(write.code, value: write.value)
            if !success {
                DispatchQueue.main.async { [weak self] in
                    self?.onWriteFailure?(write.displayID, write.code)
                }
            }
        }
    }

    func read(displayID: CGDirectDisplayID, code: UInt8, completion: @escaping (DDCValue?) -> Void) {
        queue.async { [weak self] in
            let value = self?.devices[displayID]?.readVCP(code)
            DispatchQueue.main.async {
                completion(value)
            }
        }
    }

    func clear() {
        queue.async { [weak self] in
            self?.devices.removeAll()
            self?.pending.removeAll()
        }
    }
}
