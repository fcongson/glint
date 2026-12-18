import CoreImage
import Foundation
import os

/// A colour and tone treatment baked into a developed HEIC, like a film simulation. Neutral has no table: it is the
/// plain develop.
struct Look: Identifiable, Equatable, Hashable, Sendable {
    let id: String
    let name: String
    /// What it looks like, in a few words, for the picker and VoiceOver.
    let summary: String
    /// Three or four letters, for the tool row chip.
    let short: String
    /// The `.cube` file in the app's resources, without its extension. Nil for Neutral.
    let resource: String?

    static let neutral = Look(
        id: "neutral", name: "Neutral", summary: "Flat, as the sensor saw it", short: "NEU", resource: nil)
    static let standard = Look(
        id: "standard", name: "Standard", summary: "Soft highlights, firm shadows, calm colour",
        short: "STD", resource: "GlintStandard")
    static let muted = Look(
        id: "muted", name: "Muted", summary: "Documentary colour with harder shadows", short: "MUT",
        resource: "GlintMuted")
    static let mono = Look(
        id: "mono", name: "Mono", summary: "Black and white with a gentle curve", short: "MONO",
        resource: "GlintMono")

    /// Every look Glint offers, in the order the picker shows them.
    static let all: [Look] = [.neutral, .standard, .muted, .mono]

    /// What a new install starts on; saved settings that predate looks keep `neutral`.
    static let newInstall = Look.standard

    static func withID(_ id: String?) -> Look? { all.first { $0.id == id } }

    private static let commentPrefix = "Glint look: "

    /// What a developed HEIC carries in its EXIF user comment, so the look can be read back from the file.
    var comment: String { Self.commentPrefix + name }

    static func fromComment(_ comment: String?) -> Look? {
        guard let comment, comment.hasPrefix(commentPrefix) else { return nil }
        let name = comment.dropFirst(commentPrefix.count)
        return all.first { $0.name == name }
    }

    /// The look after this one in the picker, going back to the first after the last.
    var next: Look { Self.all[((Self.all.firstIndex(of: self) ?? 0) + 1) % Self.all.count] }
}

/// The parsed tables, each read from the bundle once.
final class LookTables: @unchecked Sendable {
    static let shared = LookTables(bundle: .main)

    private let bundle: Bundle
    private let cache = OSAllocatedUnfairLock(initialState: [String: CubeLUT]())

    init(bundle: Bundle) {
        self.bundle = bundle
    }

    /// The table for `look`; nil for Neutral, and for a look whose file is missing or unreadable (logged).
    func table(for look: Look) -> CubeLUT? {
        guard let resource = look.resource else { return nil }
        if let cached = cache.withLock({ $0[resource] }) { return cached }
        guard let url = bundle.url(forResource: resource, withExtension: "cube"),
            let text = try? String(contentsOf: url, encoding: .utf8)
        else {
            Logger(subsystem: "Glint", category: "looks").error("\(resource, privacy: .public).cube is missing")
            return nil
        }
        do {
            let table = try CubeParser.parse(text)
            cache.withLock { $0[resource] = table }
            return table
        } catch {
            Logger(subsystem: "Glint", category: "looks")
                .error(
                    "\(resource, privacy: .public).cube didn't parse: \(String(describing: error), privacy: .public)")
            return nil
        }
    }
}

extension CIImage {
    /// The image with `table` applied. The table is read as Display P3, which is what Glint writes and what the
    /// looks are graded in; Core Image converts to it first.
    func applying(_ table: CubeLUT) -> CIImage {
        guard let colorSpace = CGColorSpace(name: CGColorSpace.displayP3),
            let filter = CIFilter(name: "CIColorCubeWithColorSpace")
        else { return self }
        filter.setValue(self, forKey: kCIInputImageKey)
        filter.setValue(table.size, forKey: "inputCubeDimension")
        filter.setValue(table.data, forKey: "inputCubeData")
        filter.setValue(colorSpace, forKey: "inputColorSpace")
        return filter.outputImage ?? self
    }
}
