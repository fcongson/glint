import Foundation
import Testing

@testable import Glint

@Suite("Cube parser")
struct CubeParserTests {
    /// A cube of `size` that maps every colour to itself, as `.cube` text.
    static func identityText(size: Int, header: String = "") -> String {
        var lines = [header, "LUT_3D_SIZE \(size)"]
        let last = Float(size - 1)
        for b in 0..<size {
            for g in 0..<size {
                for r in 0..<size { lines.append("\(Float(r) / last) \(Float(g) / last) \(Float(b) / last)") }
            }
        }
        return lines.joined(separator: "\n")
    }

    private func floats(_ lut: CubeLUT) -> [Float] {
        lut.data.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
    }

    @Test(arguments: [2, 17, 33]) func readsACubeOfAnySize(size: Int) throws {
        let lut = try CubeParser.parse(Self.identityText(size: size))
        #expect(lut.size == size)
        #expect(floats(lut).count == size * size * size * 4)
    }

    @Test func listsRedFastestAndAddsOpaqueAlpha() throws {
        let values = floats(try CubeParser.parse(Self.identityText(size: 2)))
        // Entry 1 is red at full, entry 2 is green at full.
        #expect(Array(values[4..<8]) == [1, 0, 0, 1])
        #expect(Array(values[8..<12]) == [0, 1, 0, 1])
    }

    @Test func readsTheTitleAndSkipsCommentsAndBlankLines() throws {
        let text = "# made by hand\n\nTITLE \"My look\"\n" + Self.identityText(size: 2) + "\n\n# the end\n"
        #expect(try CubeParser.parse(text).title == "My look")
    }

    @Test func aFileWithNoTitleHasNone() throws {
        #expect(try CubeParser.parse(Self.identityText(size: 2)).title == nil)
    }

    @Test func aDefaultDomainIsAccepted() throws {
        let text = Self.identityText(size: 2, header: "DOMAIN_MIN 0 0 0\nDOMAIN_MAX 1.0 1.0 1.0")
        #expect(try CubeParser.parse(text).size == 2)
    }

    @Test func otherDomainsAndOneDimensionalTablesAreRefusedByName() {
        #expect(throws: CubeParseError.unsupported("input domains")) {
            try CubeParser.parse(Self.identityText(size: 2, header: "DOMAIN_MAX 2 2 2"))
        }
        #expect(throws: CubeParseError.unsupported("1D tables")) {
            try CubeParser.parse("LUT_1D_SIZE 4\n0 0 0")
        }
    }

    @Test func tooFewOrTooManyEntriesAreRefused() {
        let full = Self.identityText(size: 2)
        let short = full.split(separator: "\n").dropLast().joined(separator: "\n")
        #expect(throws: CubeParseError.wrongEntryCount(expected: 8, found: 7)) { try CubeParser.parse(short) }
        #expect(throws: CubeParseError.wrongEntryCount(expected: 8, found: 9)) {
            try CubeParser.parse(full + "\n0 0 0")
        }
    }

    @Test func aFileWithoutASizeIsRefused() {
        #expect(throws: CubeParseError.missingSize) { try CubeParser.parse("0 0 0") }
        #expect(throws: CubeParseError.missingSize) { try CubeParser.parse("") }
    }

    @Test func aSizeOutsideTheLimitsIsRefusedBeforeAnythingIsAllocated() {
        #expect(throws: CubeParseError.tooLarge) { try CubeParser.parse("LUT_3D_SIZE 66") }
        #expect(throws: CubeParseError.tooLarge) { try CubeParser.parse("LUT_3D_SIZE 1") }
        #expect(throws: CubeParseError.tooLarge) { try CubeParser.parse("LUT_3D_SIZE 99999999999") }
    }

    @Test func aHugeFileIsRefused() {
        let text = String(repeating: "#", count: CubeParser.maxFileBytes + 1)
        #expect(throws: CubeParseError.tooLarge) { try CubeParser.parse(text) }
    }

    @Test func aBadNumberOrALineOfTheWrongShapeIsRefusedWithItsLine() {
        #expect(throws: CubeParseError.malformed(line: 2)) { try CubeParser.parse("LUT_3D_SIZE 2\n0 abc 0") }
        #expect(throws: CubeParseError.malformed(line: 2)) { try CubeParser.parse("LUT_3D_SIZE 2\n0 0") }
        #expect(throws: CubeParseError.malformed(line: 1)) { try CubeParser.parse("LUT_3D_SIZE two") }
    }

    @Test func valuesThatAreNotFiniteAreRefused() {
        #expect(throws: CubeParseError.notFinite) { try CubeParser.parse("LUT_3D_SIZE 2\n0 nan 0") }
        #expect(throws: CubeParseError.notFinite) { try CubeParser.parse("LUT_3D_SIZE 2\ninf 0 0") }
    }
}
