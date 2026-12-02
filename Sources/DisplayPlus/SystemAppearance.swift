import AppKit
import Foundation
import IOKit.pwr_mgt

/// Small wrapper around the private system services BetterDisplay uses for
/// Dark Mode, Night Shift and True Tone. Everything degrades gracefully when a
/// service is unavailable, so the menu can always be built safely.
@MainActor
final class SystemAppearance {
    static let shared = SystemAppearance()

    private let coreBrightness = dlopen(
        "/System/Library/PrivateFrameworks/CoreBrightness.framework/CoreBrightness",
        RTLD_NOW
    )
    private let skyLight = dlopen(
        "/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight",
        RTLD_NOW
    )

    private var blueLightClient: NSObject?
    private var trueToneClient: NSObject?

    private var themeGet: (@convention(c) () -> Bool)?
    private var themeSet: (@convention(c) (Bool) -> Void)?
    private var sleepAssertion: IOPMAssertionID = 0

    private init() {
        if let skyLight {
            if let symbol = dlsym(skyLight, "SLSGetAppearanceThemeLegacy") {
                themeGet = unsafeBitCast(symbol, to: (@convention(c) () -> Bool).self)
            }
            if let symbol = dlsym(skyLight, "SLSSetAppearanceThemeLegacy") {
                themeSet = unsafeBitCast(symbol, to: (@convention(c) (Bool) -> Void).self)
            }
        }

        if let cls = NSClassFromString("CBBlueLightClient") as? NSObject.Type {
            blueLightClient = cls.init()
        }
        if let cls = NSClassFromString("CBTrueToneClient") as? NSObject.Type {
            trueToneClient = cls.init()
        }
    }

    // MARK: - Dark Mode

    var isDarkMode: Bool {
        if let themeGet {
            return themeGet()
        }
        let match = NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua])
        return match == .darkAqua
    }

    @discardableResult
    func setDarkMode(_ enabled: Bool) -> Bool {
        guard let themeSet else { return false }
        themeSet(enabled)
        // Keep the app itself in sync immediately; the system follows shortly.
        NSApp.appearance = nil
        return true
    }

    // MARK: - Night Shift

    var isNightShiftAvailable: Bool {
        guard let client = blueLightClient else { return false }
        return client.responds(to: NSSelectorFromString("getBlueLightStatus:"))
    }

    var isNightShiftEnabled: Bool {
        guard let client = blueLightClient else { return false }
        let selector = NSSelectorFromString("getBlueLightStatus:")
        guard let imp = class_getMethodImplementation(type(of: client), selector) else { return false }
        typealias StatusFn = @convention(c) (AnyObject, Selector, UnsafeMutableRawPointer) -> Bool
        let fn = unsafeBitCast(imp, to: StatusFn.self)

        var buffer = [UInt8](repeating: 0, count: 64)
        let ok = buffer.withUnsafeMutableBytes { raw in
            fn(client, selector, raw.baseAddress!)
        }
        guard ok else { return false }
        // CBBlueLightStatus starts with { version, enabled, active, ... }.
        return buffer.count > 1 && buffer[1] != 0
    }

    @discardableResult
    func setNightShift(_ enabled: Bool) -> Bool {
        guard let client = blueLightClient else { return false }
        let selector = NSSelectorFromString("setEnabled:")
        guard client.responds(to: selector),
              let imp = class_getMethodImplementation(type(of: client), selector)
        else { return false }

        typealias SetFn = @convention(c) (AnyObject, Selector, Bool) -> Bool
        let fn = unsafeBitCast(imp, to: SetFn.self)
        _ = fn(client, selector, enabled)
        return true
    }

    // MARK: - Prevent sleep

    var preventsSleep: Bool { sleepAssertion != 0 }

    @discardableResult
    func setPreventSleep(_ enabled: Bool) -> Bool {
        if enabled {
            guard sleepAssertion == 0 else { return true }
            var assertion: IOPMAssertionID = 0
            let reason = "Display+ mantiene la pantalla activa" as CFString
            let result = IOPMAssertionCreateWithName(
                kIOPMAssertionTypeNoDisplaySleep as CFString,
                IOPMAssertionLevel(kIOPMAssertionLevelOn),
                reason,
                &assertion
            )
            guard result == kIOReturnSuccess else { return false }
            sleepAssertion = assertion
            return true
        }

        guard sleepAssertion != 0 else { return true }
        IOPMAssertionRelease(sleepAssertion)
        sleepAssertion = 0
        return true
    }

    // MARK: - True Tone

    var isTrueToneAvailable: Bool {
        callBool(on: trueToneClient, selector: "available") ?? false
    }

    var isTrueToneEnabled: Bool {
        callBool(on: trueToneClient, selector: "enabled") ?? false
    }

    @discardableResult
    func setTrueTone(_ enabled: Bool) -> Bool {
        guard let client = trueToneClient else { return false }
        let selector = NSSelectorFromString("setEnabled:")
        guard client.responds(to: selector),
              let imp = class_getMethodImplementation(type(of: client), selector)
        else { return false }

        typealias SetFn = @convention(c) (AnyObject, Selector, Bool) -> Void
        let fn = unsafeBitCast(imp, to: SetFn.self)
        fn(client, selector, enabled)
        return true
    }

    private func callBool(on client: NSObject?, selector name: String) -> Bool? {
        guard let client else { return nil }
        let selector = NSSelectorFromString(name)
        guard client.responds(to: selector),
              let imp = class_getMethodImplementation(type(of: client), selector)
        else { return nil }

        typealias BoolFn = @convention(c) (AnyObject, Selector) -> Bool
        let fn = unsafeBitCast(imp, to: BoolFn.self)
        return fn(client, selector)
    }
}
