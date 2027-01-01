import AppKit
import Observation
import UniformTypeIdentifiers

@Observable
final class AppModel {
    /// High enough to find the real limit of a display that reports too little.
    static let unlockedNits = 4000.0

    private(set) var displays: [Display] = []
    private(set) var records: [String: CalibrationRecord] = [:]
    private(set) var busy: String?
    /// Things that currently distort the calibration, by display.
    private(set) var interference: [String: [String]] = [:]
    var selection: String?
    var message: String?

    @ObservationIgnored private var window: CalibrationWindow?

    init() {
        refresh()
        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in MainActor.assumeIsolated { self?.refresh() } }
    }

    var selected: Display? { displays.first { $0.id == selection } }

    func refresh() {
        displays = Display.external()
        if selected == nil { selection = displays.first?.id }
        for display in displays {
            do { records[display.id] = try CalibrationStore.load(display.id) }
            catch { message = String(localized: "The saved record for \(display.name) can’t be read: \(error.localizedDescription)") }
        }
    }

    // MARK: Interference

    /// Runs as long as the calling view exists, so problems appear and disappear as they happen.
    func watchInterference() async {
        while !Task.isCancelled {
            for display in displays {
                let found = await findInterference(display)
                if interference[display.id] != found { interference[display.id] = found }
            }
            try? await Task.sleep(for: .seconds(3))
        }
    }

    private func findInterference(_ display: Display) async -> [String] {
        var found: [String] = []
        if BetterDisplay.isRunning {
            if let state = await BetterDisplay.state(for: display) {
                if !state.activeAdjustments.isEmpty {
                    let adjustments = state.activeAdjustments.formatted(.list(type: .and))
                    found.append(String(localized: "BetterDisplay is changing the picture right now (\(adjustments)). Set it back to the defaults there, otherwise the calibration won’t be accurate."))
                }
                if state.protectsProfile {
                    found.append(String(localized: "BetterDisplay’s HDR profile protection is on and would undo the saturation set in Externity."))
                }
            } else {
                found.append(String(localized: "BetterDisplay is running but not responding, so Externity can’t check whether it changes the picture. Turn on CLI access in its Integration & AI section."))
            }
            if BetterDisplay.managesOverride(for: display) {
                found.append(String(localized: "BetterDisplay manages system settings for this display model. Using Apply there may overwrite the brightness set by Externity."))
            }
        }
        if found.isEmpty, !display.hasNeutralGammaTable {
            found.append(String(localized: "Another app is adjusting the display’s colors, so macOS clips HDR. Turn its adjustments off before calibrating."))
        }
        // A saved calibration has to stay in place; during calibration the values change on purpose.
        if window == nil, busy == nil, let record = records[display.id], !record.isUnfinished {
            let luminance = try? LuminanceOverride.luminance(in: overrideFile(display))
            if luminance != record.writtenLuminance {
                found.append(String(localized: "The brightness saved by Externity has been changed. Calibrate again to restore it."))
            }
            if ProfileAssignment.current(for: display) != record.profile ?? record.originalProfile {
                found.append(String(localized: "The display is using a different color profile than the one Externity saved."))
            }
        }
        return found
    }

    // MARK: Calibration

    func begin(_ display: Display) {
        perform {
            let record = try startRecord(display)
            // Brightness is measured with the original colors, also when recalibrating.
            try ProfileAssignment.assign(record.originalProfile, to: display)
            open(CalibrationSession(display: display, previous: records[display.id]?.calibration))
        }
    }

    /// Activates the chosen saturation for the final before/after comparison.
    func applyProfile(_ session: CalibrationSession) {
        perform { try installProfile(name: session.name, saturation: session.saturation, for: session.display) }
    }

    func showOriginalProfile(_ original: Bool, _ session: CalibrationSession) {
        guard let record = records[session.display.id] else { return }
        perform { try ProfileAssignment.assign(original ? record.originalProfile : record.profile ?? record.originalProfile, to: session.display) }
    }

    /// Temporarily raises the limit so the pattern can go past what the display reports.
    func unlock(_ session: CalibrationSession) {
        closeWindow()
        run("Unlocking higher brightness…") { [self] in
            do {
                let display = try await setLuminance(Self.unlockedNits, for: session.display)
                open(session.moved(to: display))
            } catch is Administrator.Cancelled {
                open(session)
            }
        }
    }

    func cancel(_ session: CalibrationSession) {
        closeWindow()
        if let original = session.originalBrightness { DisplayBrightness.set(original, on: session.display) }
        run("Restoring the previous state…") { [self] in try await settle(session.display) }
    }

    func save(_ session: CalibrationSession) {
        closeWindow()
        run("Saving the calibration…") { [self] in
            do { try await apply(session.result, to: session.display) }
            catch is Administrator.Cancelled { open(session) }
        }
    }

    // MARK: Saved calibration

    func rename(_ display: Display, to name: String) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, var calibration = records[display.id]?.calibration, calibration.name != name else { return }
        calibration.name = name
        perform {
            // The name is stored inside the profile, so macOS only shows the new one after installing it again.
            try installProfile(name: name, saturation: calibration.saturation, for: display)
            var record = records[display.id]!
            record.calibration = calibration
            try update(display, record)
        }
    }

    func exportCalibration(_ display: Display) {
        guard let calibration = records[display.id]?.calibration else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [Self.fileType]
        panel.nameFieldStringValue = calibration.name.replacingOccurrences(of: "/", with: "-")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        perform { try CalibrationFile.encode(calibration, base: CalibrationStore.baseProfile()).write(to: url, options: .atomic) }
    }

    func importCalibration(_ display: Display) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [Self.fileType]
        panel.message = String(localized: "Choose a calibration exported from Externity. It will be applied to \(display.name).")
        panel.prompt = String(localized: "Import")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        run("Importing the calibration…") { [self] in
            let calibration: Calibration
            do { calibration = try CalibrationFile.decode(Data(contentsOf: url)) }
            catch is CalibrationFile.Failure {
                throw UserFacingError("“\(url.lastPathComponent)” doesn’t contain an Externity calibration.")
            }
            _ = try startRecord(display)
            do { try await apply(calibration, to: display) }
            catch is Administrator.Cancelled {
                try await settle(display)
                throw Administrator.Cancelled()
            }
        }
    }

    private static let fileType = UTType(filenameExtension: "icc")!

    /// Remembers the state before the first change, and marks the display as being in between.
    private func startRecord(_ display: Display) throws -> CalibrationRecord {
        var record = try records[display.id] ?? CalibrationRecord(
            originalLuminance: LuminanceOverride.luminance(in: overrideFile(display)),
            originalProfile: ProfileAssignment.current(for: display)
        )
        record.isUnfinished = true
        try update(display, record)
        return record
    }

    private func apply(_ calibration: Calibration, to display: Display) async throws {
        let display = try await setLuminance(calibration.peakNits, for: display)
        try installProfile(name: calibration.name, saturation: calibration.saturation, for: display)
        var record = records[display.id]!
        record.calibration = calibration
        record.isUnfinished = false
        try update(display, record)
        message = String(localized: "The calibration “\(calibration.name)” is saved and active.")
    }

    // MARK: Undoing

    /// True after a crash or a cancelled password prompt left a half-finished calibration behind.
    func needsCleanup(_ display: Display) -> Bool {
        window == nil && busy == nil && records[display.id]?.isUnfinished == true
    }

    func cleanUp(_ display: Display) { run("Restoring the previous state…") { [self] in try await settle(display) } }

    func restore(_ display: Display) {
        run("Restoring the original settings…") { [self] in
            guard var record = records[display.id] else { return }
            record.calibration = nil
            record.isUnfinished = true
            try update(display, record)
            try await settle(display)
            message = String(localized: "The display is back to its original settings.")
        }
    }

    // MARK: Changes to the system

    /// Brings the display to its saved calibration, or to its original state when there is none.
    private func settle(_ display: Display) async throws {
        guard let record = records[display.id] else { return }
        if let calibration = record.calibration {
            try installProfile(name: calibration.name, saturation: calibration.saturation, for: display)
        } else {
            try installProfile(name: "", saturation: 0, for: display)
        }
        var display = display
        if record.writtenLuminance != record.settledLuminance {
            display = try await setLuminance(record.settledLuminance, for: display)
        }
        if record.calibration == nil {
            try CalibrationStore.remove(display.id)
            records[display.id] = nil
        } else if var settled = records[display.id] {
            settled.isUnfinished = false
            try update(display, settled)
        }
    }

    private func installProfile(name: String, saturation: Double, for display: Display) throws {
        var record = records[display.id]!
        let old = record.profile
        record.profile = saturation > 0 ? try CalibrationStore.writeProfile(name: name, saturation: saturation) : nil
        try ProfileAssignment.assign(record.profile ?? record.originalProfile, to: display)
        try update(display, record)
        if let old { try? FileManager.default.removeItem(at: old) }
    }

    /// Passing `nil` puts the original value back.
    private func setLuminance(_ nits: Double?, for display: Display) async throws -> Display {
        var record = records[display.id]!
        guard record.writtenLuminance != nits else { return display }
        let file = try overrideFile(display)
        let change = if let nits { try display.override.setting(nits, in: file) }
        else { try display.override.restoring(record.originalLuminance, in: file) }
        try Administrator.run(display.override.command(for: change), reason: String(localized: "Externity wants to change the peak brightness of \(display.name)."))
        record.writtenLuminance = nits
        try update(display, record)

        let before = display.peakNits
        guard DisplayConnection.reload(display) else {
            throw UserFacingError("The value is saved, but the display can’t be reloaded. Disconnect it and connect it again.")
        }
        let target = nits ?? record.originalLuminance
        for _ in 0..<80 {
            try await Task.sleep(for: .milliseconds(250))
            guard let current = Display.external().first(where: { $0.id == display.id }), current.supportsHDR else { continue }
            let reached = target.map { abs(current.peakNits - $0) < max(1, $0 * 0.01) } ?? (abs(current.peakNits - before) > 1)
            if reached {
                refresh()
                return current
            }
        }
        refresh()
        // Without a target the display may simply report the same value as before.
        if target == nil, let current = displays.first(where: { $0.id == display.id }) { return current }
        throw UserFacingError("The value is saved, but macOS hasn’t picked it up yet. Disconnect the display and connect it again, or restart your Mac.")
    }

    private func overrideFile(_ display: Display) throws -> Data? {
        let path = display.override.path
        guard FileManager.default.fileExists(atPath: path) else { return nil }
        return try Data(contentsOf: URL(filePath: path))
    }

    private func update(_ display: Display, _ record: CalibrationRecord) throws {
        try CalibrationStore.save(record, for: display.id)
        records[display.id] = record
    }

    // MARK: Plumbing

    private func open(_ session: CalibrationSession) {
        guard let screen = session.display.screen else {
            message = String(localized: "\(session.display.name) isn’t connected.")
            return
        }
        window = CalibrationWindow(model: self, session: session, screen: screen)
        window?.makeKeyAndOrderFront(nil)
    }

    private func closeWindow() {
        window?.orderOut(nil)
        window = nil
    }

    private func perform(_ work: () throws -> Void) {
        do { try work() } catch { message = error.localizedDescription }
    }

    private func run(_ title: String.LocalizationValue, _ work: @escaping () async throws -> Void) {
        busy = String(localized: title)
        Task {
            do { try await work() }
            catch is Administrator.Cancelled { message = String(localized: "The password prompt was cancelled, so the display’s brightness hasn’t changed.") }
            catch { message = error.localizedDescription }
            busy = nil
        }
    }
}
