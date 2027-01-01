import Foundation

/// What BetterDisplay is currently doing to a display, read through its documented JSON interface.
struct BetterDisplayState: Equatable {
    /// Names of adjustments that change the picture right now.
    let activeAdjustments: [String]
    /// BetterDisplay puts its own profile back whenever another app assigns one.
    let protectsProfile: Bool

    enum Failure: Error { case unavailable }

    private struct Adjustment {
        let feature: String, neutral: Double, name: String
        /// "Suspend Image Adjustments" turns off everything except brightness.
        var canBeSuspended = true
    }

    private static let adjustments = [
        Adjustment(feature: "softwareBrightness", neutral: 1, name: String(localized: "software dimming"), canBeSuspended: false),
        Adjustment(feature: "brightnessUpscaling", neutral: 0, name: String(localized: "brightness upscaling"), canBeSuspended: false),
        Adjustment(feature: "gain", neutral: 0, name: String(localized: "gain")),
        Adjustment(feature: "rGain", neutral: 0, name: String(localized: "red gain")),
        Adjustment(feature: "gGain", neutral: 0, name: String(localized: "green gain")),
        Adjustment(feature: "bGain", neutral: 0, name: String(localized: "blue gain")),
        Adjustment(feature: "gamma", neutral: 0, name: String(localized: "gamma")),
        Adjustment(feature: "rGamma", neutral: 0, name: String(localized: "red gamma")),
        Adjustment(feature: "gGamma", neutral: 0, name: String(localized: "green gamma")),
        Adjustment(feature: "bGamma", neutral: 0, name: String(localized: "blue gamma")),
        Adjustment(feature: "contrast", neutral: 0, name: String(localized: "contrast")),
        Adjustment(feature: "temperature", neutral: 0, name: String(localized: "color temperature")),
        Adjustment(feature: "saturation", neutral: 1, name: String(localized: "saturation")),
        Adjustment(feature: "hue", neutral: 0, name: String(localized: "hue")),
        Adjustment(feature: "quantization", neutral: 1, name: String(localized: "number of colors")),
        Adjustment(feature: "inverted", neutral: 0, name: String(localized: "color inversion")),
    ]

    static func request(displayUUID: String) -> String {
        let features = (adjustments.map(\.feature) + ["suspendImageAdjustments", "protectHDRProfile"]).map { "\"\($0)\":null" }
        return "{\"commands\":[\"get\"],\"parameters\":{\"UUID\":\"\(displayUUID)\",\(features.joined(separator: ","))}}"
    }

    init(response: Data) throws {
        guard let object = try? JSONSerialization.jsonObject(with: response) as? [String: Any],
              let results = object["results"] as? [[String: Any]] else { throw Failure.unavailable }
        // Features this display does not support are reported as failed and cannot interfere.
        var values: [String: Double] = [:]
        for result in results where result["status"] as? String == "succeeded" {
            guard let feature = result["feature"] as? String, let value = result["value"] as? NSNumber else { continue }
            values[feature] = value.doubleValue
        }
        guard !values.isEmpty else { throw Failure.unavailable }
        let isSuspended = values["suspendImageAdjustments"] == 1
        activeAdjustments = Self.adjustments.filter { adjustment in
            guard let value = values[adjustment.feature], !(isSuspended && adjustment.canBeSuspended) else { return false }
            return abs(value - adjustment.neutral) > 0.001
        }.map(\.name)
        protectsProfile = values["protectHDRProfile"] == 1
    }
}
