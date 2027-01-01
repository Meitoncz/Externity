import AppKit
@preconcurrency import ColorSync
import IOKit

/// An external display as macOS currently sees it.
struct Display: Identifiable, Equatable {
    let id: String
    let displayID: CGDirectDisplayID
    let name: String
    let override: LuminanceOverride
    /// Peak luminance macOS works with. `NSScreen` reports it relative to a 100-nit white.
    let peakNits: Double

    var supportsHDR: Bool { peakNits > 100 }

    var screen: NSScreen? { NSScreen.screens.first { $0.displayID == displayID } }

    static func external() -> [Display] {
        NSScreen.screens.compactMap { screen in
            guard let displayID = screen.displayID, CGDisplayIsBuiltin(displayID) == 0,
                  let uuid = CGDisplayCreateUUIDFromDisplayID(displayID)?.takeRetainedValue() else { return nil }
            return Display(
                id: CFUUIDCreateString(nil, uuid) as String,
                displayID: displayID,
                name: screen.localizedName,
                override: LuminanceOverride(vendor: CGDisplayVendorNumber(displayID), product: CGDisplayModelNumber(displayID)),
                peakNits: screen.maximumPotentialExtendedDynamicRangeColorComponentValue * 100
            )
        }
    }

    /// A non-neutral gamma table makes macOS clip everything above SDR white.
    var hasNeutralGammaTable: Bool {
        var count: UInt32 = 0
        let capacity = CGDisplayGammaTableCapacity(displayID)
        var red = [CGGammaValue](repeating: 0, count: Int(capacity)), green = red, blue = red
        guard CGGetDisplayTransferByTable(displayID, capacity, &red, &green, &blue, &count) == .success, count > 1
        else { return true }
        return (0..<Int(count)).allSatisfy { index in
            let expected = Float(index) / Float(count - 1)
            return [red, green, blue].allSatisfy { abs($0[index] - expected) < 0.01 }
        }
    }
}

extension NSScreen {
    var displayID: CGDirectDisplayID? {
        deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
    }
}

struct UserFacingError: LocalizedError {
    let errorDescription: String?
    init(_ message: String.LocalizationValue) { errorDescription = String(localized: message) }
    init(verbatim message: String) { errorDescription = message }
}

enum ProfileAssignment {
    private static var deviceClass: CFString { kColorSyncDisplayDeviceClass.takeUnretainedValue() }

    /// The profile the user picked, or `nil` when the display uses its factory profile.
    static func current(for display: Display) -> URL? {
        guard let uuid = CFUUIDCreateFromString(nil, display.id as CFString),
              let info = ColorSyncDeviceCopyDeviceInfo(deviceClass, uuid)?.takeRetainedValue() as? [String: Any],
              let custom = info[kColorSyncCustomProfiles.takeUnretainedValue() as String] as? [String: Any]
        else { return nil }
        return custom.values.lazy.compactMap { $0 as? URL }.first
    }

    static func assign(_ profile: URL?, to display: Display) throws {
        let value: Any = profile ?? NSNull()
        let key = kColorSyncDeviceDefaultProfileID.takeUnretainedValue() as String
        guard let uuid = CFUUIDCreateFromString(nil, display.id as CFString),
              ColorSyncDeviceSetCustomProfiles(deviceClass, uuid, [key: value] as CFDictionary)
        else { throw UserFacingError("macOS refused to assign the color profile.") }
    }
}

enum Administrator {
    struct Cancelled: Error {}

    /// Shows the system password prompt. Externity never sees the password.
    static func run(_ command: String, reason: String) throws {
        func quoted(_ text: String) -> String {
            "\"" + text.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
        }
        let source = "do shell script \(quoted(command)) with prompt \(quoted(reason)) with administrator privileges"
        var error: NSDictionary?
        NSAppleScript(source: source)?.executeAndReturnError(&error)
        guard let error else { return }
        if error[NSAppleScript.errorNumber] as? Int == -128 { throw Cancelled() }
        if let message = error[NSAppleScript.errorMessage] as? String { throw UserFacingError(verbatim: message) }
        throw UserFacingError("The display settings couldn’t be written.")
    }
}

@_silgen_name("IOAVServiceCreateWithService")
private func IOAVServiceCreateWithService(_ allocator: CFAllocator?, _ service: io_service_t) -> Unmanaged<CFTypeRef>?
@_silgen_name("IOAVServiceCopyEDID")
private func IOAVServiceCopyEDID(_ service: CFTypeRef, _ edid: UnsafeMutablePointer<Unmanaged<CFData>?>) -> IOReturn
@_silgen_name("IOAVServiceSetVirtualEDIDMode")
private func IOAVServiceSetVirtualEDIDMode(_ service: CFTypeRef, _ mode: UInt32, _ edid: CFData?) -> IOReturn

enum DisplayConnection {
    /// Makes macOS detect the display again, which also rereads its override file.
    /// Returns false when the display has no native connection, such as through DisplayLink.
    static func reload(_ display: Display) -> Bool {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("DCPAVServiceProxy"), &iterator) == KERN_SUCCESS
        else { return false }
        defer { IOObjectRelease(iterator) }
        var reloaded = false
        while case let service = IOIteratorNext(iterator), service != 0 {
            defer { IOObjectRelease(service) }
            guard let av = IOAVServiceCreateWithService(nil, service)?.takeRetainedValue() else { continue }
            var copy: Unmanaged<CFData>?
            guard IOAVServiceCopyEDID(av, &copy) == kIOReturnSuccess, let edid = copy?.takeRetainedValue() as Data?,
                  edid.count >= 12,
                  UInt32(edid[8]) << 8 | UInt32(edid[9]) == display.override.vendor,
                  UInt32(edid[11]) << 8 | UInt32(edid[10]) == display.override.product else { continue }
            if IOAVServiceSetVirtualEDIDMode(av, 0, nil) == kIOReturnSuccess { reloaded = true }
        }
        return reloaded
    }
}

/// The ordinary brightness setting, which in HDR mode decides how bright SDR white is.
enum DisplayBrightness {
    private typealias Getter = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
    private typealias Setter = @convention(c) (CGDirectDisplayID, Float) -> Int32

    private static let library = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_NOW)

    /// `nil` when macOS cannot control the brightness of this display.
    static func current(_ display: Display) -> Double? {
        guard let symbol = dlsym(library, "DisplayServicesGetBrightness") else { return nil }
        var value: Float = 0
        guard unsafeBitCast(symbol, to: Getter.self)(display.displayID, &value) == 0 else { return nil }
        return Double(value)
    }

    static func set(_ value: Double, on display: Display) {
        guard let symbol = dlsym(library, "DisplayServicesSetBrightness") else { return }
        _ = unsafeBitCast(symbol, to: Setter.self)(display.displayID, Float(value))
    }
}

/// BetterDisplay can write the same override file and can clip HDR while its image adjustments are active.
enum BetterDisplay {
    private static let identifier = "pro.betterdisplay.BetterDisplay"

    private static var executable: URL? {
        NSRunningApplication.runningApplications(withBundleIdentifier: identifier).first?.executableURL
    }

    static var isRunning: Bool { executable != nil }

    /// `nil` when BetterDisplay does not answer, for example with its command line access turned off.
    static func state(for display: Display) async -> BetterDisplayState? {
        guard let executable else { return nil }
        let response = await ask(executable, BetterDisplayState.request(displayUUID: display.id))
        return try? BetterDisplayState(response: response)
    }

    @concurrent nonisolated private static func ask(_ executable: URL, _ request: String) async -> Data {
        let process = Process(), output = Pipe()
        process.executableURL = executable
        process.arguments = ["json", "-request=" + request]
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return Data() }
        DispatchQueue.global().asyncAfter(deadline: .now() + 3) { if process.isRunning { process.terminate() } }
        let data = (try? output.fileHandleForReading.readToEnd()) ?? Data()
        process.waitUntilExit()
        return data
    }

    static func managesOverride(for display: Display) -> Bool {
        let key = "overridesEnabled@v\(display.override.vendor)m\(display.override.product)"
        return CFPreferencesCopyAppValue(key as CFString, identifier as CFString) as? Bool ?? false
    }
}
