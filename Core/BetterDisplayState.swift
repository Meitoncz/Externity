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
        Adjustment(feature: "softwareBrightness", neutral: 1, name: "softwarové stmívání", canBeSuspended: false),
        Adjustment(feature: "brightnessUpscaling", neutral: 0, name: "zvýšení jasu", canBeSuspended: false),
        Adjustment(feature: "gain", neutral: 0, name: "zesílení"),
        Adjustment(feature: "rGain", neutral: 0, name: "zesílení červené"),
        Adjustment(feature: "gGain", neutral: 0, name: "zesílení zelené"),
        Adjustment(feature: "bGain", neutral: 0, name: "zesílení modré"),
        Adjustment(feature: "gamma", neutral: 0, name: "gamma"),
        Adjustment(feature: "rGamma", neutral: 0, name: "gamma červené"),
        Adjustment(feature: "gGamma", neutral: 0, name: "gamma zelené"),
        Adjustment(feature: "bGamma", neutral: 0, name: "gamma modré"),
        Adjustment(feature: "contrast", neutral: 0, name: "kontrast"),
        Adjustment(feature: "temperature", neutral: 0, name: "teplota barev"),
        Adjustment(feature: "saturation", neutral: 1, name: "sytost"),
        Adjustment(feature: "hue", neutral: 0, name: "odstín"),
        Adjustment(feature: "quantization", neutral: 1, name: "počet barev"),
        Adjustment(feature: "inverted", neutral: 0, name: "inverze barev"),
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
