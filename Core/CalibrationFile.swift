import ColorSync
import Foundation

struct Calibration: Codable, Equatable {
    var name: String
    var saturation: Double
    var peakNits: Double
    var date: Date
}

/// A calibration as a single ICC file. Other apps see an ordinary display profile; the values ICC has
/// no place for, such as peak brightness, travel in a private tag.
enum CalibrationFile {
    static let nitsRange = 80.0...PQ.maximumNits

    private static let tag = "extn"
    /// ICC `dataType` holding binary data: signature, four reserved bytes, flag.
    private static let header = Data("data".utf8) + Data([0, 0, 0, 0, 0, 0, 0, 1])

    enum Failure: Error { case notACalibration }

    static func encode(_ calibration: Calibration, base: Data) throws -> Data {
        let data = try SaturationProfile.make(from: base, name: calibration.name, saturation: calibration.saturation)
        guard let source = ColorSyncProfileCreate(data as CFData, nil)?.takeRetainedValue(),
              let profile = ColorSyncProfileCreateMutableCopy(source)?.takeRetainedValue() else { throw Failure.notACalibration }
        ColorSyncProfileSetTag(profile, tag as CFString, try header + JSONEncoder().encode(calibration) as CFData)
        guard let result = ColorSyncProfileCopyData(profile, nil)?.takeRetainedValue() else { throw Failure.notACalibration }
        return result as Data
    }

    static func decode(_ data: Data) throws -> Calibration {
        guard let profile = ColorSyncProfileCreate(data as CFData, nil)?.takeRetainedValue(),
              let contents = ColorSyncProfileCopyTag(profile, tag as CFString)?.takeRetainedValue() as Data?,
              contents.starts(with: header),
              let calibration = try? JSONDecoder().decode(Calibration.self, from: contents.dropFirst(header.count)),
              !calibration.name.isEmpty,
              nitsRange.contains(calibration.peakNits),
              SaturationProfile.range.contains(calibration.saturation) else { throw Failure.notACalibration }
        return calibration
    }
}
