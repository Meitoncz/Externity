import Foundation

/// The display override file that macOS reads for one vendor and product ID.
/// BetterDisplay writes the same file, so only `key` is ever changed and everything else is preserved.
struct LuminanceOverride: Equatable {
    static let key = "DisplayMaxLuminance"
    static let root = "/Library/Displays/Contents/Resources/Overrides"

    let vendor: UInt32
    let product: UInt32

    enum Failure: Error { case unreadableFile }

    /// What the file should become. `nil` contents mean the file should be removed.
    struct Change: Equatable { let contents: Data? }

    var directory: String { Self.root + "/DisplayVendorID-" + String(vendor, radix: 16) }
    var path: String { directory + "/DisplayProductID-" + String(product, radix: 16) }

    static func luminance(in file: Data?) throws -> Double? {
        try dictionary(file)[key].flatMap { ($0 as? NSNumber)?.doubleValue }
    }

    func setting(_ nits: Double, in file: Data?) throws -> Change {
        var contents = try Self.dictionary(file)
        contents[Self.key] = nits
        contents["DisplayVendorID"] = contents["DisplayVendorID"] ?? Int(vendor)
        contents["DisplayProductID"] = contents["DisplayProductID"] ?? Int(product)
        return Change(contents: try Self.encode(contents))
    }

    /// Puts back the value from before Externity touched the file, keeping changes other apps made since.
    func restoring(_ original: Double?, in file: Data?) throws -> Change {
        var contents = try Self.dictionary(file)
        contents[Self.key] = original
        let identifiers: Set = ["DisplayVendorID", "DisplayProductID"]
        guard contents.keys.contains(where: { !identifiers.contains($0) }) else { return Change(contents: nil) }
        return Change(contents: try Self.encode(contents))
    }

    /// Shell command that applies the change as root. The contents travel in the command itself,
    /// so there is no temporary file another process could swap.
    func command(for change: Change) -> String {
        guard let contents = change.contents else { return "/bin/rm -f '\(path)'" }
        let staged = path + ".externity"
        return "/bin/mkdir -p '\(directory)' && /bin/echo '\(contents.base64EncodedString())' | /usr/bin/base64 -D > '\(staged)'"
            + " && /bin/chmod 644 '\(staged)' && /bin/mv -f '\(staged)' '\(path)'"
    }

    private static func dictionary(_ file: Data?) throws -> [String: Any] {
        guard let file else { return [:] }
        guard let contents = try? PropertyListSerialization.propertyList(from: file, format: nil) as? [String: Any]
        else { throw Failure.unreadableFile }
        return contents
    }

    private static func encode(_ contents: [String: Any]) throws -> Data {
        try PropertyListSerialization.data(fromPropertyList: contents, format: .xml, options: 0)
    }
}
