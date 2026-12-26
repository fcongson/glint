import Foundation
import Testing
import simd

@testable import Glint

@Suite("Packed look")
struct PackedLookTests {
    private static let shares = (1...LookCatalog.maxOnLockScreen).map { LockScreenLooks.byteBudget / $0 }

    private func builtIn(_ look: Look) throws -> LookTable {
        try #require(LookTables.shared.table(for: look))
    }

    /// How far apart two tables are, in code values out of 255, over a spread of colours.
    private func difference(_ a: LookTable, _ b: LookTable, saturation: Double = 1) -> Double {
        let first = LookLookup(a), second = LookLookup(b)
        var total = 0.0
        for index in 0..<1000 {
            let raw = SIMD3<Double>(Double(index % 10), Double(index / 10 % 10), Double(index / 100)) / 9
            let grey = (raw.x + raw.y + raw.z) / 3
            let colour = SIMD3<Double>(repeating: grey) + (raw - SIMD3<Double>(repeating: grey)) * saturation
            total += simd_reduce_add(simd_abs(first(colour) - second(colour))) / 3
        }
        return total / 1000 * 255
    }

    @Test(arguments: [Look.standard, .muted, .mono])
    func aLookStaysCloseAtEveryShareOfTheBudget(look: Look) throws {
        let original = try builtIn(look)
        for share in Self.shares {
            let packed = try #require(PackedLook.pack(original, budget: share))
            #expect(packed.count <= share)
            let back = try #require(PackedLook.unpack(packed))
            #expect(back.isConsistent)
            #expect(difference(original, back) < 2, "\(look.name) at \(share) bytes")
            #expect(difference(original, back, saturation: 0) < 1, "\(look.name) greys at \(share) bytes")
        }
    }

    @Test func aCurveComesBackAsACubeOverTheSameDomain() throws {
        let values: [Float] = [0.1, 0.1, 0.1, 0.5, 0.6, 0.4, 0.9, 0.9, 0.9]
        let curve = LookTable(
            title: nil, domain: 0...2, body: .curve(count: 3, data: values.withUnsafeBytes { Data($0) }))
        let back = try #require(PackedLook.pack(curve, budget: Self.shares[0]).flatMap(PackedLook.unpack))
        #expect(back.cubeSize == PackedLook.largestSide)
        #expect(back.domain == 0...2)
        #expect(difference(curve, back) < 3)
    }

    @Test func aBudgetTooSmallForAnyCopyGivesNothing() throws {
        #expect(PackedLook.pack(try builtIn(.standard), budget: 20) == nil)
    }

    @Test func damagedDataIsRefused() throws {
        let packed = try #require(PackedLook.pack(try builtIn(.standard), budget: Self.shares[0]))
        #expect(PackedLook.unpack(Data()) == nil)
        #expect(PackedLook.unpack(packed.prefix(packed.count / 2)) == nil)
        var wrongVersion = packed
        wrongVersion[wrongVersion.startIndex] = 99
        #expect(PackedLook.unpack(wrongVersion) == nil)
    }
}
