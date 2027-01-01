import ColorSync
import CoreGraphics
import Foundation
import Testing
@testable import ExternityCore

private let displayP3 = try! Data(contentsOf: URL(fileURLWithPath: "/System/Library/ColorSync/Profiles/Display P3.icc"))

@Test func pqMatchesReferenceValues() {
    #expect(abs(PQ.signal(nits: 100) - 0.5081) < 0.0001)
    #expect(abs(PQ.signal(nits: 1000) - 0.7518) < 0.0001)
    for nits in [0.005, 1, 203, 1387.4, 10_000] {
        #expect(abs(PQ.nits(signal: PQ.signal(nits: nits)) - nits) < nits * 1e-6)
    }
}

@Test func profileIsAcceptedByColorSyncUnderItsNewName() throws {
    let data = try SaturationProfile.make(from: displayP3, name: "Obývák – sytý", saturation: 0.2)
    let profile = try #require(ColorSyncProfileCreate(data as CFData, nil)?.takeRetainedValue())
    #expect(ColorSyncProfileVerify(profile, nil, nil))
    #expect(ColorSyncProfileCopyDescriptionString(profile)?.takeRetainedValue() as String? == "Obývák – sytý")
}

@Test func profileChangesOnlyPrimariesAndKeepsWhite() throws {
    func tag(_ data: Data, _ name: String) -> Data? {
        let profile = ColorSyncProfileCreate(data as CFData, nil)!.takeRetainedValue()
        return ColorSyncProfileCopyTag(profile, name as CFString)?.takeRetainedValue() as Data?
    }
    func white(_ data: Data) -> [Int] {
        let primaries = ["rXYZ", "gXYZ", "bXYZ"].map { [UInt8](tag(data, $0)!) }
        return (0..<3).map { axis in
            primaries.reduce(0) { sum, bytes in
                let offset = 8 + 4 * axis
                let value = bytes[offset..<offset + 4].reduce(UInt32(0)) { $0 << 8 | UInt32($1) }
                return sum + Int(Int32(bitPattern: value))
            }
        }
    }
    let data = try SaturationProfile.make(from: displayP3, name: "Test", saturation: 0.3)
    for name in ["rTRC", "gTRC", "bTRC", "wtpt", "chad"] { #expect(tag(data, name) == tag(displayP3, name)) }
    #expect(tag(data, "vcgt") == nil)
    #expect(tag(data, "rXYZ") != tag(displayP3, "rXYZ"))
    for (new, old) in zip(white(data), white(displayP3)) { #expect(abs(new - old) <= 2) }
}

@Test func maximumSaturationKeepsDisplayWideGamut() throws {
    func isWide(_ saturation: Double) throws -> Bool {
        let data = try SaturationProfile.make(from: displayP3, name: "Test", saturation: saturation)
        return try #require(CGColorSpace(iccData: data as CFData)).isWideGamutRGB
    }
    #expect(try isWide(SaturationProfile.range.upperBound))
    #expect(try !isWide(0.05), "The limit no longer applies and the range can be widened")
}

@Test func truncatedProfileIsRejected() {
    #expect(throws: SaturationProfile.Failure.self) {
        try SaturationProfile.make(from: displayP3.prefix(200), name: "Test", saturation: 0.1)
    }
}

@Test func exportedCalibrationIsAValidProfileAndImportsUnchanged() throws {
    let calibration = Calibration(name: "Obývák – večer", saturation: 0.02, peakNits: 2600, date: Date(timeIntervalSinceReferenceDate: 820_534_246.7))
    let data = try CalibrationFile.encode(calibration, base: displayP3)
    let profile = try #require(ColorSyncProfileCreate(data as CFData, nil)?.takeRetainedValue())
    #expect(ColorSyncProfileVerify(profile, nil, nil))
    #expect(ColorSyncProfileCopyDescriptionString(profile)?.takeRetainedValue() as String? == calibration.name)
    #expect(try CalibrationFile.decode(data) == calibration)
}

@Test func filesWithoutAUsableCalibrationAreRejected() throws {
    #expect(throws: CalibrationFile.Failure.self) { try CalibrationFile.decode(displayP3) }
    #expect(throws: CalibrationFile.Failure.self) { try CalibrationFile.decode(Data("garbage".utf8)) }
    for (saturation, nits) in [(0.0, 1e9), (0.0, 1.0), (0.9, 2600.0)] {
        let data = try CalibrationFile.encode(Calibration(name: "X", saturation: saturation, peakNits: nits, date: .now), base: displayP3)
        #expect(throws: CalibrationFile.Failure.self) { try CalibrationFile.decode(data) }
    }
}

private func response(_ values: [String: Any], failed: [String] = []) -> Data {
    let results = values.map { ["feature": $0.key, "status": "succeeded", "value": $0.value] as [String: Any] }
        + failed.map { ["feature": $0, "status": "failed"] }
    return try! JSONSerialization.data(withJSONObject: ["results": results])
}

@Test func neutralBetterDisplayDoesNotInterfere() throws {
    let state = try BetterDisplayState(response: response(
        ["softwareBrightness": 1, "brightnessUpscaling": false, "gamma": 0, "saturation": 1, "inverted": false, "protectHDRProfile": false],
        failed: ["hue"]
    ))
    #expect(state.activeAdjustments.isEmpty && !state.protectsProfile)
}

@Test func activeBetterDisplayAdjustmentsAreNamed() throws {
    let state = try BetterDisplayState(response: response(
        ["softwareBrightness": 0.8, "brightnessUpscaling": true, "gamma": -0.34, "saturation": 1, "protectHDRProfile": true]
    ))
    #expect(state.activeAdjustments == ["software dimming", "brightness upscaling", "gamma"])
    #expect(state.protectsProfile)
}

@Test func suspendingLeavesOnlyBrightnessActive() throws {
    let state = try BetterDisplayState(response: response(
        ["softwareBrightness": 0.8, "gamma": -0.34, "suspendImageAdjustments": true]
    ))
    #expect(state.activeAdjustments == ["software dimming"])
}

@Test func missingBetterDisplayAnswerIsNotTreatedAsNeutral() {
    #expect(throws: BetterDisplayState.Failure.self) { try BetterDisplayState(response: Data()) }
    #expect(throws: BetterDisplayState.Failure.self) { try BetterDisplayState(response: response([:], failed: ["gamma"])) }
}

private let tv = LuminanceOverride(vendor: 0x51ec, product: 0x9653)

private func plist(_ change: LuminanceOverride.Change) -> NSDictionary? {
    change.contents.flatMap { try? PropertyListSerialization.propertyList(from: $0, format: nil) as? NSDictionary }
}

private func file(_ contents: [String: Any]) -> Data {
    try! PropertyListSerialization.data(fromPropertyList: contents, format: .binary, options: 0)
}

@Test func overridePathUsesLowercaseHex() {
    #expect(tv.path == "/Library/Displays/Contents/Resources/Overrides/DisplayVendorID-51ec/DisplayProductID-9653")
}

@Test func settingKeepsKeysWrittenByOtherApps() throws {
    let existing = file(["DisplayProductName": "TV", "scale-resolutions": [Data([1, 2])], "DisplayMaxLuminance": 700])
    let result = plist(try tv.setting(1000, in: existing))
    #expect(result == ["DisplayProductName": "TV", "scale-resolutions": [Data([1, 2])], "DisplayMaxLuminance": 1000.0,
                       "DisplayVendorID": 0x51ec, "DisplayProductID": 0x9653])
}

@Test func restoringRemovesFileWeCreated() throws {
    let ours = try tv.setting(1000, in: nil).contents
    #expect(try tv.restoring(nil, in: ours) == LuminanceOverride.Change(contents: nil))
    #expect(try tv.restoring(nil, in: nil) == LuminanceOverride.Change(contents: nil))
}

@Test func restoringKeepsForeignChangesAndOriginalValue() throws {
    let later = file(["DisplayMaxLuminance": 1000, "DisplayProductName": "Added later"])
    #expect(plist(try tv.restoring(700, in: later)) == ["DisplayMaxLuminance": 700.0, "DisplayProductName": "Added later"])
    #expect(plist(try tv.restoring(nil, in: later)) == ["DisplayProductName": "Added later"])
}

@Test func unreadableOverrideIsNeverReplaced() {
    #expect(throws: LuminanceOverride.Failure.self) { try tv.setting(1000, in: Data("garbage".utf8)) }
}

@Test func commandWritesExactContentsAndRemovesFile() throws {
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString).path
    defer { try? FileManager.default.removeItem(atPath: root) }
    func run(_ command: String) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", command.replacingOccurrences(of: LuminanceOverride.root, with: root)]
        try process.run()
        process.waitUntilExit()
        #expect(process.terminationStatus == 0)
    }
    let path = tv.path.replacingOccurrences(of: LuminanceOverride.root, with: root)
    let change = try tv.setting(1000, in: nil)
    try run(tv.command(for: change))
    #expect(FileManager.default.contents(atPath: path) == change.contents)
    try run(tv.command(for: LuminanceOverride.Change(contents: nil)))
    #expect(!FileManager.default.fileExists(atPath: path))
}
