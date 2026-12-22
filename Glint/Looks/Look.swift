import CoreImage
import Foundation
import os

/// A colour and tone treatment baked into a developed HEIC, like a film simulation. Neutral has no table: it is the
/// plain develop.
struct Look: Identifiable, Equatable, Hashable, Sendable {
    enum Kind: Sendable { case builtIn, imported }

    let id: String
    let name: String
    /// What it looks like, in a few words, for the picker and VoiceOver.
    let summary: String
    /// Three or four letters, for the tool row chip.
    let short: String
    /// The `.cube` file in the app's resources, without its extension. Nil for Neutral and for imports, whose
    /// tables are in the `LookStore`.
    let resource: String?
    let kind: Kind
    /// The colour the look's table expects (`InputSpace`).
    let inputSpace: InputSpace

    init(
        id: String, name: String, summary: String, short: String, resource: String?, kind: Kind = .builtIn,
        inputSpace: InputSpace = .glintNeutral
    ) {
        self.id = id
        self.name = name
        self.summary = summary
        self.short = short
        self.resource = resource
        self.kind = kind
        self.inputSpace = inputSpace
    }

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

    /// The looks Glint ships, in the order the picker starts with. Imported looks join them in a `LookCatalog`.
    static let builtIn: [Look] = [.neutral, .standard, .muted, .mono]

    /// What a new install starts on; saved settings that predate looks keep `neutral`.
    static let newInstall = Look.standard

    static func imported(id: String, name: String, inputSpace: InputSpace) -> Look {
        Look(
            id: id, name: name, summary: "Imported, \(inputSpace.name)",
            short: String(name.filter { !$0.isWhitespace }.prefix(4)).uppercased(), resource: nil, kind: .imported,
            inputSpace: inputSpace)
    }

    private static let commentPrefix = "Glint look: "

    /// What a developed HEIC carries in its EXIF user comment, so the look can be read back from the file.
    var comment: String { Self.commentPrefix + name }

    /// The look a photo says it was developed with. A built-in is found by name; any other name is an imported look,
    /// which may have been renamed or deleted since, so it is known only by that name.
    static func fromComment(_ comment: String?) -> Look? {
        guard let comment, comment.hasPrefix(commentPrefix) else { return nil }
        let name = String(comment.dropFirst(commentPrefix.count))
        guard !name.isEmpty else { return nil }
        return builtIn.first { $0.name == name } ?? .imported(id: "", name: name, inputSpace: .glintNeutral)
    }
}

/// The parsed tables, each read from the bundle once.
final class LookTables: @unchecked Sendable {
    static let shared = LookTables(bundle: .main, store: .shared)

    private let bundle: Bundle
    private let store: LookStore?
    private let cache = OSAllocatedUnfairLock(initialState: [String: LookTable]())

    init(bundle: Bundle, store: LookStore? = nil) {
        self.bundle = bundle
        self.store = store
    }

    /// The table for `look`; nil for Neutral, and for a look whose file is missing or unreadable (logged).
    func table(for look: Look) -> LookTable? {
        if look.kind == .imported { return importedTable(look.id) }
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

extension LookTables {
    private func importedTable(_ id: String) -> LookTable? {
        guard let store else { return nil }
        let key = "import:" + id
        if let cached = cache.withLock({ $0[key] }) { return cached }
        guard let table = store.table(id: id) else { return nil }
        cache.withLock { $0[key] = table }
        return table
    }

    /// The table to apply for `look`, and the space to read it in. A look made for a log input is converted once per
    /// space and kept.
    func prepared(for look: Look) -> (table: LookTable, space: InputSpace)? {
        guard let raw = table(for: look) else { return nil }
        guard look.inputSpace.isLog else { return (raw, look.inputSpace) }
        let key = "baked:\(look.id):\(look.inputSpace.rawValue)"
        if let cached = cache.withLock({ $0[key] }) { return (cached, .glintNeutral) }
        let baked = LookBaker.prepared(raw, for: look.inputSpace).table
        cache.withLock { $0[key] = baked }
        return (baked, .glintNeutral)
    }

    /// Lets go of a deleted look's table.
    func forget(_ id: String) {
        cache.withLock { cache in
            cache["import:" + id] = nil
            cache = cache.filter { !$0.key.hasPrefix("baked:\(id):") }
        }
    }
}

/// The parameter Core Image's colour-cube filters read the table's colour space from.
private let inputColorSpaceKey = "inputColorSpace"

extension CIImage {
    /// The image with `table` applied, in the space the table expects (`InputSpace`). Core Image converts into that
    /// space first and back after, so a P3 photo goes through an sRGB table as sRGB. A table over a range other
    /// than 0…1 first has that range scaled onto 0…1; a 1D curve is the whole table, a cube is looked up after.
    func applying(_ table: LookTable, in space: InputSpace = .glintNeutral) -> CIImage {
        switch table.body {
        case .curve(_, let data):
            return curves(data, over: table.domain, in: space)
        case .cube(let size, let data):
            let input = table.usesDefaultDomain ? self : curves(Self.identityCurve, over: table.domain, in: space)
            guard let filter = CIFilter(name: "CIColorCubeWithColorSpace") else { return self }
            filter.setValue(input, forKey: kCIInputImageKey)
            filter.setValue(size, forKey: "inputCubeDimension")
            filter.setValue(data, forKey: "inputCubeData")
            filter.setValue(space.colorSpace, forKey: inputColorSpaceKey)
            return filter.outputImage ?? self
        }
    }

    /// Two points, 0 and 1, which over a domain scale it onto 0…1.
    private static let identityCurve = [Float]([0, 0, 0, 1, 1, 1]).withUnsafeBytes { Data($0) }

    private func curves(_ data: Data, over domain: ClosedRange<Float>, in space: InputSpace) -> CIImage {
        guard let filter = CIFilter(name: "CIColorCurves") else { return self }
        filter.setValue(self, forKey: kCIInputImageKey)
        filter.setValue(data, forKey: "inputCurvesData")
        filter.setValue(
            CIVector(x: CGFloat(domain.lowerBound), y: CGFloat(domain.upperBound)), forKey: "inputCurvesDomain")
        filter.setValue(space.colorSpace, forKey: inputColorSpaceKey)
        return filter.outputImage ?? self
    }
}
