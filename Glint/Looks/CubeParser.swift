import Foundation

/// A 3D colour lookup table as Core Image wants it: `size`³ entries of red, green, blue, alpha floats, red varying
/// fastest, as a `.cube` file lists them.
struct CubeLUT: Sendable, Equatable {
    let size: Int
    let title: String?
    let data: Data

    var entryCount: Int { size * size * size }
}

enum CubeParseError: Error, Equatable {
    case tooLarge  // the file, or the cube it declares
    case missingSize
    case unsupported(String)  // a 1D table, or an input domain other than 0…1
    case malformed(line: Int)
    case wrongEntryCount(expected: Int, found: Int)
    case notFinite
}

/// Reads `.cube` text. The file is untrusted, so every limit is checked and a bad file is an error, never a crash.
/// Handles `TITLE`, `LUT_3D_SIZE` and comments; a 1D table or a `DOMAIN_MIN`/`DOMAIN_MAX` other than 0…1 isn't
/// supported yet and is refused by name.
enum CubeParser {
    static let maxFileBytes = 10_000_000
    static let sizeRange = 2...65

    static func parse(_ text: String) throws -> CubeLUT {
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
        var size: Int?
        var title: String?
        var values: [Float] = []

        mutating func read(_ line: String, number: Int) throws {
            let words = line.split(whereSeparator: \.isWhitespace)
            switch words[0] {
            case "TITLE": title = Self.title(of: line)
            case "LUT_3D_SIZE": try setSize(words, number: number)
            case "LUT_1D_SIZE": throw CubeParseError.unsupported("1D tables")
            case "DOMAIN_MIN", "DOMAIN_MAX": try checkDomain(words, number: number)
            default: try addEntry(words, number: number)
            }
        }

        private static func title(of line: String) -> String {
            line.dropFirst("TITLE".count).trimmingCharacters(in: .whitespaces)
                .trimmingCharacters(in: CharacterSet(charactersIn: "\""))
        }

        private mutating func setSize(_ words: [Substring], number: Int) throws {
            guard words.count == 2, let n = Int(words[1]) else { throw CubeParseError.malformed(line: number) }
            guard sizeRange.contains(n) else { throw CubeParseError.tooLarge }
            size = n
            values.reserveCapacity(n * n * n * 4)
        }

        private func checkDomain(_ words: [Substring], number: Int) throws {
            let expected: Float = words[0] == "DOMAIN_MIN" ? 0 : 1
            let parsed = words.dropFirst().compactMap { Float($0) }
            guard words.count == 4, parsed.count == 3 else { throw CubeParseError.malformed(line: number) }
            guard parsed.allSatisfy({ $0 == expected }) else { throw CubeParseError.unsupported("input domains") }
        }

        private mutating func addEntry(_ words: [Substring], number: Int) throws {
            guard let size else { throw CubeParseError.missingSize }
            let parsed = words.compactMap { Float($0) }
            guard words.count == 3, parsed.count == 3 else { throw CubeParseError.malformed(line: number) }
            guard parsed.allSatisfy(\.isFinite) else { throw CubeParseError.notFinite }
            let expected = size * size * size
            guard values.count < expected * 4 else {
                throw CubeParseError.wrongEntryCount(expected: expected, found: values.count / 4 + 1)
            }
            values.append(contentsOf: parsed)
            values.append(1)
        }

        func finish() throws -> CubeLUT {
            guard let size else { throw CubeParseError.missingSize }
            let expected = size * size * size
            guard values.count == expected * 4 else {
                throw CubeParseError.wrongEntryCount(expected: expected, found: values.count / 4)
            }
            return CubeLUT(
                size: size, title: title?.isEmpty == false ? title : nil, data: values.withUnsafeBytes { Data($0) })
        }
    }
}
