import Foundation
import Testing
import simd

@testable import Glint

@Suite("Look baker")
struct LookBakerTests {
    private let last = Double(LookBaker.size - 1)
    private let middle = LookBaker.size / 2
    private let tableSize = 33

    /// F-Log2 code back to reflection, the data sheet's inverse (section 2-3), written out separately from the code.
    private func reflection(fromCode code: Double) -> Double {
        let (a, b, c, d, e, f) = (FLog2.a, FLog2.b, FLog2.c, FLog2.d, FLog2.e, FLog2.f)
        return code >= e * FLog2.cut1 + f ? pow(10, (code - d) / c) / a - b / a : (code - f) / e
    }

    /// A cube that does what a camera's F-Log2 to Rec.709 table does, without any film look: log in, the
    /// scene's colours moved from F-Gamut to Rec.709, and the display curve out. It takes back the anchor, so the
    /// develop's light comes out unchanged.
    private func neutralFLog2Table() throws -> LookTable {
        let size = tableSize
        let move = Gamut.fGamut.matrix(to: .rec709)
        var lines = ["LUT_3D_SIZE \(size)"]
        for b in 0..<size {
            for g in 0..<size {
                for r in 0..<size {
                    let scene = SIMD3<Double>(Double(r), Double(g), Double(b)) / Double(size - 1)
                    let linear = move * scene.mapped { reflection(fromCode: $0) / FLog2.reflectionPerLinear }
                    let code = linear.mapped { DisplayCurve.encode(min(max($0, 0), 1)) }
                    lines.append("\(code.x) \(code.y) \(code.z)")
                }
            }
        }
        return try CubeParser.parse(lines.joined(separator: "\n"))
    }

    /// The colour at lattice point (r, g, b) of a baked cube.
    private func entry(_ table: LookTable, _ r: Int, _ g: Int, _ b: Int) -> SIMD3<Double> {
        let size = table.cubeSize ?? 1
        let values = table.data.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
        let at = ((b * size + g) * size + r) * 4
        return [Double(values[at]), Double(values[at + 1]), Double(values[at + 2])]
    }

    private func close(_ a: SIMD3<Double>, _ b: SIMD3<Double>, within tolerance: Double) -> Bool {
        abs(a.x - b.x) <= tolerance && abs(a.y - b.y) <= tolerance && abs(a.z - b.z) <= tolerance
    }

    @Test func tablesForOrdinarySpacesAreLeftAlone() throws {
        let table = try CubeParser.parse(CubeParserTests.identityText(size: 5))
        for space in [InputSpace.srgb, .glintNeutral] {
            let ready = LookBaker.prepared(table, for: space)
            #expect(ready.table == table && ready.space == space)
        }
    }

    @Test func aLogTableBecomesAnOrdinaryGlintCube() throws {
        let ready = LookBaker.prepared(try neutralFLog2Table(), for: .fLog2)
        #expect(ready.space == .glintNeutral)
        #expect(ready.table.cubeSize == LookBaker.size && ready.table.usesDefaultDomain && ready.table.isConsistent)
    }

    /// Without a film look the chain must give back what went in; this is what proves the curve, both gamut moves and
    /// their order are right.
    @Test func aTableThatOnlyUndoesTheLogCurveLeavesInGamutColoursAsTheyWere() throws {
        let baked = LookBaker.prepared(try neutralFLog2Table(), for: .fLog2).table
        let points = [(24, 24, 24), (12, 12, 12), (40, 40, 40), (19, 24, 29), (34, 26, 19), (14, 28, 20), (3, 3, 3)]
        for (r, g, b) in points {
            let put = SIMD3<Double>(Double(r), Double(g), Double(b)) / last
            let got = entry(baked, r, g, b)
            #expect(close(got, put, within: 0.02), "(\(r), \(g), \(b)) of \(LookBaker.size - 1) came out \(got)")
        }
    }

    @Test func anIdentityTableGivesTheLogCodeOfTheLight() throws {
        let identity = try CubeParser.parse(CubeParserTests.identityText(size: tableSize))
        let baked = LookBaker.prepared(identity, for: .fLog2).table
        for level in [0.125, 0.25, 0.5, 0.75, 1].map({ Int(last * $0) }) {
            let light = DisplayCurve.decode(Double(level) / last)
            let expected = FLog2.encode(light * FLog2.reflectionPerLinear)
            let got = entry(baked, level, level, level)
            #expect(close(got, [expected, expected, expected], within: 0.012), "level \(level): \(got)")
        }
    }

    @Test func aCurveBakesToo() throws {
        let curve = try CubeParser.parse("LUT_1D_SIZE 2\n0 0 0\n1 1 1")
        let baked = LookBaker.prepared(curve, for: .fLog2).table
        let expected = FLog2.encode(DisplayCurve.decode(Double(middle) / last) * FLog2.reflectionPerLinear)
        #expect(close(entry(baked, middle, middle, middle), [expected, expected, expected], within: 0.005))
    }

    @Test func aTablesTitleSurvivesTheBake() throws {
        let table = try CubeParser.parse(CubeParserTests.identityText(size: 3, header: "TITLE \"PROVIA\""))
        #expect(LookBaker.prepared(table, for: .fLog2).table.title == "PROVIA")
    }

    @Test func aSecondBakeOfTheSameTableIsTheSame() throws {
        let table = try neutralFLog2Table()
        #expect(LookBaker.prepared(table, for: .fLog2).table == LookBaker.prepared(table, for: .fLog2).table)
    }
}
