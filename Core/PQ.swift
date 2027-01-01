import Foundation

/// SMPTE ST 2084. Sliders work in PQ signal space so that equal steps look equally large.
enum PQ {
    static let maximumNits = 10_000.0

    private static let m1 = 2610.0 / 16384
    private static let m2 = 2523.0 / 4096 * 128
    private static let c1 = 3424.0 / 4096
    private static let c2 = 2413.0 / 4096 * 32
    private static let c3 = 2392.0 / 4096 * 32

    static func signal(nits: Double) -> Double {
        let y = pow(min(max(nits / maximumNits, 0), 1), m1)
        return pow((c1 + c2 * y) / (1 + c3 * y), m2)
    }

    static func nits(signal: Double) -> Double {
        let e = pow(min(max(signal, 0), 1), 1 / m2)
        return maximumNits * pow(max(e - c1, 0) / (c2 - c3 * e), 1 / m1)
    }
}
