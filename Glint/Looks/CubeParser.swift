import Foundation

/// What a `.cube` file holds, ready for Core Image: a 3D cube (`size`³ entries of red, green, blue, alpha floats,
/// red varying fastest, as the file lists them) or a 1D curve (`count` entries of red, green, blue floats), and the
/// range of input values the table covers, 0…1 unless the file says otherwise.
struct LookTable: Sendable, Equatable, Codable {
    enum Body: Sendable, Equatable, Codable {
        case cube(size: Int, data: Data)
        case curve(count: Int, data: Data)
    }

    let title: String?
    let domain: ClosedRange<Float>
    let body: Body

    var cubeSize: Int? {
        if case .cube(let size, _) = body { size } else { nil }
    }

    var curveCount: Int? {
        if case .curve(let count, _) = body { count } else { nil }
    }

    var data: Data {
        switch body {
        case .cube(_, let data), .curve(_, let data): data
        }
    }

    var usesDefaultDomain: Bool { domain == 0...1 }

    /// Whether the numbers are as many as the size says, so a damaged file can't be handed to Core Image.
    var isConsistent: Bool {
        switch body {
        case .cube(let size, let data):
            CubeParser.sizeRange.contains(size) && data.count == size * size * size * 4 * MemoryLayout<Float>.size
        case .curve(let count, let data):
            CubeParser.curveRange.contains(count) && data.count == count * 3 * MemoryLayout<Float>.size
        }
    }
}

private enum TableKind { case cube, curve }

enum CubeParseError: Error, Equatable {
    case tooLarge  // the file, or the table it declares
    case missingSize
    case unsupported(String)  // 1D and 3D tables in one file, or an input domain that differs between channels
    case malformed(line: Int)
    case wrongEntryCount(expected: Int, found: Int)
    case notFinite
}

/// Reads `.cube` text. The file is untrusted, so every limit is checked and a bad file is an error, never a crash.
/// Handles `TITLE`, `LUT_3D_SIZE`, `LUT_1D_SIZE`, `DOMAIN_MIN`, `DOMAIN_MAX` and comments. A file with both a 1D and
/// a 3D table is refused by name, since the order of their entries isn't something to guess; so is a domain that
/// differs between red, green and blue.
enum CubeParser {
    static let maxFileBytes = 10_000_000
    static let sizeRange = 2...65
    static let curveRange = 2...65_536

    static func parse(_ text: String) throws -> LookTable {
        guard text.utf8.count <= maxFileBytes else { throw CubeParseError.tooLarge }
        var reader = Reader()
        for (index, raw) in text.split(whereSeparator: \.isNewline).enumerated() {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("#") { continue }
            try reader.read(line, number: index + 1)
        }
        return try reader.finish()
    }

    private struct Reader {
        var kind: TableKind?
        var size = 0
        var entries = 0  // how many the declared size asks for
        var title: String?
        var domainMin: [Float] = [0, 0, 0]
        var domainMax: [Float] = [1, 1, 1]
        var values: [Float] = []

        mutating func read(_ line: String, number: Int) throws {
            let words = line.split(whereSeparator: \.isWhitespace)
            switch words[0] {
            case "TITLE": title = Self.title(of: line)
            case "LUT_3D_SIZE": try setSize(words, number: number, kind: .cube)
            case "LUT_1D_SIZE": try setSize(words, number: number, kind: .curve)
            case "DOMAIN_MIN": domainMin = try Self.triple(words, number: number)
            case "DOMAIN_MAX": domainMax = try Self.triple(words, number: number)
            default: try addEntry(words, number: number)
            }
        }

        private static func title(of line: String) -> String {
            line.dropFirst("TITLE".count).trimmingCharacters(in: .whitespaces)
                .trimmingCharacters(in: CharacterSet(charactersIn: "\""))
        }

        private mutating func setSize(_ words: [Substring], number: Int, kind new: TableKind) throws {
            guard words.count == 2, let n = Int(words[1]) else { throw CubeParseError.malformed(line: number) }
            if let kind, kind != new { throw CubeParseError.unsupported("1D and 3D tables in one file") }
            guard (new == .cube ? CubeParser.sizeRange : CubeParser.curveRange).contains(n) else {
                throw CubeParseError.tooLarge
            }
            kind = new
            size = n
            entries = new == .cube ? n * n * n : n
            values.reserveCapacity(entries * (new == .cube ? 4 : 3))
        }

        private static func triple(_ words: [Substring], number: Int) throws -> [Float] {
            let parsed = words.dropFirst().compactMap { Float($0) }
            guard words.count == 4, parsed.count == 3 else { throw CubeParseError.malformed(line: number) }
            guard parsed.allSatisfy(\.isFinite) else { throw CubeParseError.notFinite }
            return parsed
        }

        private var width: Int { kind == .cube ? 4 : 3 }

        private mutating func addEntry(_ words: [Substring], number: Int) throws {
            guard kind != nil else { throw CubeParseError.missingSize }
            let parsed = words.compactMap { Float($0) }
            guard words.count == 3, parsed.count == 3 else { throw CubeParseError.malformed(line: number) }
            guard parsed.allSatisfy(\.isFinite) else { throw CubeParseError.notFinite }
            guard values.count < entries * width else {
                throw CubeParseError.wrongEntryCount(expected: entries, found: values.count / width + 1)
            }
            values.append(contentsOf: parsed)
            if kind == .cube { values.append(1) }
        }

        func finish() throws -> LookTable {
            guard let kind else { throw CubeParseError.missingSize }
            guard values.count == entries * width else {
                throw CubeParseError.wrongEntryCount(expected: entries, found: values.count / width)
            }
            guard Set(domainMin).count == 1, Set(domainMax).count == 1 else {
                throw CubeParseError.unsupported("input domains that differ between channels")
            }
            guard domainMin[0] < domainMax[0] else { throw CubeParseError.unsupported("an empty input domain") }
            let data = values.withUnsafeBytes { Data($0) }
            let body: LookTable.Body = kind == .cube ? .cube(size: size, data: data) : .curve(count: size, data: data)
            return LookTable(
                title: title?.isEmpty == false ? title : nil, domain: domainMin[0]...domainMax[0], body: body)
        }
    }
}
