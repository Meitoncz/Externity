import Foundation

/// Derives a display profile from Display P3 by moving its primaries toward white.
/// macOS then drives the panel harder to reach the same colors, which raises saturation.
/// Tone curves are left alone and no `vcgt` is added: both can make macOS clip HDR.
enum SaturationProfile {
    /// Above roughly 0.032 the profile covers less than 93.5 % of P3. macOS then stops treating the display
    /// as wide gamut, and Safari and other players stop offering HDR video on it.
    static let range = 0.0...0.03

    /// Saturation as the user sees it, with the whole usable range spread over 0 to 100.
    static func percent(_ saturation: Double) -> Int { Int((saturation / range.upperBound * 100).rounded()) }

    enum Failure: Error { case malformedProfile }

    static func make(from base: Data, name: String, saturation: Double) throws -> Data {
        var bytes = [UInt8](base)
        let tags = try tagTable(bytes)
        guard let red = tags["rXYZ"], let green = tags["gXYZ"], let blue = tags["bXYZ"],
              let description = tags["desc"] else { throw Failure.malformedProfile }

        let offsets = [red, green, blue].map { $0.offset + 8 }
        let primaries = offsets.map { offset in
            (0..<3).map { Double(Int32(bitPattern: read(bytes, offset + 4 * $0))) }
        }
        for axis in 0..<3 {
            let white = primaries.reduce(0) { $0 + $1[axis] }
            for (primary, offset) in zip(primaries, offsets) {
                let value = (1 - saturation) * primary[axis] + saturation * white / 3
                write(UInt32(bitPattern: Int32(value.rounded())), to: &bytes, at: offset + 4 * axis)
            }
        }

        let text = name.data(using: .utf16BigEndian)!
        pad(&bytes)
        write(UInt32(bytes.count), to: &bytes, at: description.entry + 4)
        write(UInt32(28 + text.count), to: &bytes, at: description.entry + 8)
        bytes += Array("mluc".utf8) + [0, 0, 0, 0]
        for value in [UInt32(1), 12] { append(value, to: &bytes) }
        bytes += Array("enUS".utf8)
        for value in [UInt32(text.count), 28] { append(value, to: &bytes) }
        bytes += text
        pad(&bytes)

        write(UInt32(bytes.count), to: &bytes, at: 0)
        // The profile ID is an MD5 of the contents; zero means "not computed".
        bytes.replaceSubrange(84..<100, with: repeatElement(0, count: 16))
        return Data(bytes)
    }

    private struct Tag { let entry: Int, offset: Int, size: Int }

    private static func tagTable(_ bytes: [UInt8]) throws -> [String: Tag] {
        guard bytes.count >= 132 else { throw Failure.malformedProfile }
        let count = Int(read(bytes, 128))
        guard count <= (bytes.count - 132) / 12 else { throw Failure.malformedProfile }
        var tags: [String: Tag] = [:]
        for index in 0..<count {
            let entry = 132 + 12 * index
            let tag = Tag(entry: entry, offset: Int(read(bytes, entry + 4)), size: Int(read(bytes, entry + 8)))
            guard tag.size >= 20, tag.offset + tag.size <= bytes.count else { continue }
            tags[String(decoding: bytes[entry..<entry + 4], as: UTF8.self)] = tag
        }
        return tags
    }

    private static func read(_ bytes: [UInt8], _ offset: Int) -> UInt32 {
        bytes[offset..<offset + 4].reduce(0) { $0 << 8 | UInt32($1) }
    }

    private static func write(_ value: UInt32, to bytes: inout [UInt8], at offset: Int) {
        for index in 0..<4 { bytes[offset + index] = UInt8(truncatingIfNeeded: value >> (24 - 8 * index)) }
    }

    private static func append(_ value: UInt32, to bytes: inout [UInt8]) {
        bytes += [0, 0, 0, 0]
        write(value, to: &bytes, at: bytes.count - 4)
    }

    private static func pad(_ bytes: inout [UInt8]) {
        while bytes.count % 4 != 0 { bytes.append(0) }
    }
}
