import AppKit
import ColorSync
import Foundation

/// Reads and changes the ICC color profile associated with a display through
/// ColorSync, the same public API the system's Display settings use.
@MainActor
final class ColorProfileController {
    static let shared = ColorProfileController()

    struct Profile: Identifiable, Hashable {
        let url: URL

        var id: String { url.path }
        var name: String { url.deletingPathExtension().lastPathComponent }
    }

    private let directories = [
        NSHomeDirectory() + "/Library/ColorSync/Profiles",
        "/Library/ColorSync/Profiles/Displays",
        "/Library/ColorSync/Profiles",
        "/System/Library/ColorSync/Profiles"
    ]

    private init() {}

    // MARK: - Listing

    func profiles() -> [Profile] {
        var seen = Set<String>()
        var result: [Profile] = []

        for directory in directories {
            guard let items = try? FileManager.default.contentsOfDirectory(atPath: directory) else { continue }
            for item in items {
                let lower = item.lowercased()
                guard lower.hasSuffix(".icc") || lower.hasSuffix(".icm") else { continue }
                let url = URL(fileURLWithPath: directory).appendingPathComponent(item)
                let key = url.resolvingSymlinksInPath().path
                guard seen.insert(key).inserted else { continue }
                result.append(Profile(url: url))
            }
        }

        return result.sorted {
            $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
    }

    func currentProfileURL(for displayID: CGDirectDisplayID) -> URL? {
        guard let info = deviceInfo(for: displayID) else { return nil }

        if let custom = info[customProfilesKey] as? [String: Any] {
            if let defaultID = custom[defaultProfileIDKey] as? String,
               let url = custom[defaultID] {
                return urlFrom(customValue: url)
            }
            if let url = custom.values.first {
                return urlFrom(customValue: url)
            }
        }

        return factoryProfileURL(from: info)
    }

    func factoryProfileURL(for displayID: CGDirectDisplayID) -> URL? {
        guard let info = deviceInfo(for: displayID) else { return nil }
        return factoryProfileURL(from: info)
    }

    func isCurrent(_ profile: Profile, for displayID: CGDirectDisplayID) -> Bool {
        guard let current = currentProfileURL(for: displayID) else { return false }
        return current.resolvingSymlinksInPath().path == profile.url.resolvingSymlinksInPath().path
    }

    // MARK: - Writing

    @discardableResult
    func setProfile(_ profile: Profile, for displayID: CGDirectDisplayID) -> Bool {
        apply(url: profile.url, displayID: displayID)
    }

    @discardableResult
    func restoreFactoryProfile(for displayID: CGDirectDisplayID) -> Bool {
        guard let url = factoryProfileURL(for: displayID) else { return false }
        return apply(url: url, displayID: displayID)
    }

    private func apply(url: URL, displayID: CGDirectDisplayID) -> Bool {
        guard let uuid = CGDisplayCreateUUIDFromDisplayID(displayID)?.takeRetainedValue() else {
            return false
        }
        let deviceClass = kColorSyncDisplayDeviceClass.takeUnretainedValue()
        let info: [String: Any] = [defaultProfileIDKey: url]
        return ColorSyncDeviceSetCustomProfiles(deviceClass, uuid, info as CFDictionary)
    }

    // MARK: - ColorSync plumbing

    private var customProfilesKey: String {
        kColorSyncCustomProfiles.takeUnretainedValue() as String
    }

    private var factoryProfilesKey: String {
        kColorSyncFactoryProfiles.takeUnretainedValue() as String
    }

    private var defaultProfileIDKey: String {
        kColorSyncDeviceDefaultProfileID.takeUnretainedValue() as String
    }

    private var profileURLKey: String {
        kColorSyncDeviceProfileURL.takeUnretainedValue() as String
    }

    private func deviceInfo(for displayID: CGDirectDisplayID) -> NSDictionary? {
        guard let uuid = CGDisplayCreateUUIDFromDisplayID(displayID)?.takeRetainedValue() else {
            return nil
        }
        let deviceClass = kColorSyncDisplayDeviceClass.takeUnretainedValue()
        guard let info = ColorSyncDeviceCopyDeviceInfo(deviceClass, uuid) else { return nil }
        return info.takeRetainedValue() as NSDictionary
    }

    private func factoryProfileURL(from info: NSDictionary) -> URL? {
        guard let factory = info[factoryProfilesKey] as? [String: Any] else { return nil }

        let entry: [String: Any]?
        if let defaultID = factory[defaultProfileIDKey] as? String {
            entry = factory[defaultID] as? [String: Any]
        } else {
            entry = factory.values.compactMap { $0 as? [String: Any] }.first
        }

        guard let raw = entry?[profileURLKey] else { return nil }
        return urlFrom(customValue: raw)
    }

    private func urlFrom(customValue: Any) -> URL? {
        if let url = customValue as? URL { return url }
        if let string = customValue as? String, let url = URL(string: string) { return url }
        return nil
    }
}
