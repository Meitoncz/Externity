import Foundation

struct Calibration: Codable, Equatable {
    var name: String
    var saturation: Double
    var peakNits: Double
    var date: Date
}

/// What the display looked like before Externity, plus what Externity has done to it since.
/// Written before the first change, so an interrupted calibration can always be undone.
struct CalibrationRecord: Codable, Equatable {
    let originalLuminance: Double?
    let originalProfile: URL?
    /// Luminance Externity currently has in the override file, if any.
    var writtenLuminance: Double?
    var profile: URL?
    var calibration: Calibration?
    /// Set while the display is in a temporary state, so a crash can be detected on the next launch.
    var isUnfinished = true

    /// Luminance that should be in place when no calibration is running.
    var settledLuminance: Double? { calibration?.peakNits }
}

enum CalibrationStore {
    private static let directory = URL.applicationSupportDirectory.appending(path: "Externity", directoryHint: .isDirectory)
    private static let profiles = URL.libraryDirectory.appending(path: "ColorSync/Profiles", directoryHint: .isDirectory)

    static func load(_ display: String) throws -> CalibrationRecord? {
        let file = url(display)
        guard FileManager.default.fileExists(atPath: file.path) else { return nil }
        return try JSONDecoder().decode(CalibrationRecord.self, from: Data(contentsOf: file))
    }

    static func save(_ record: CalibrationRecord, for display: String) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try JSONEncoder().encode(record).write(to: url(display), options: .atomic)
    }

    static func remove(_ display: String) throws {
        try FileManager.default.removeItem(at: url(display))
    }

    /// Every profile gets its own file name, because macOS keeps using a cached copy of an overwritten one.
    static func writeProfile(name: String, saturation: Double) throws -> URL {
        let base = try Data(contentsOf: URL(filePath: "/System/Library/ColorSync/Profiles/Display P3.icc"))
        let data = try SaturationProfile.make(from: base, name: name, saturation: saturation)
        try FileManager.default.createDirectory(at: profiles, withIntermediateDirectories: true)
        let file = profiles.appending(path: "Externity-\(UUID().uuidString).icc")
        try data.write(to: file, options: .atomic)
        return file
    }

    private static func url(_ display: String) -> URL { directory.appending(path: display + ".json") }
}
