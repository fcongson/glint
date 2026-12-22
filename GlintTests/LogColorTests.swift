import Foundation
import Testing
import simd

@testable import Glint

@Suite("Log colour")
struct LogColorTests {
    private func tenBit(_ reflection: Double) -> Double { FLog2.encode(reflection) * 1023 }

    /// Fujifilm's F-Log2 Data Sheet Ver.1.1, section 2-2: 95 for 0%, 400 for 18% and 570 for 90% reflection.
    @Test func theCurveHitsTheCodeValuesTheDataSheetPrints() {
        #expect(abs(tenBit(0) - 95) < 0.5)
        #expect(abs(tenBit(0.18) - 400) < 0.5)
        #expect(abs(tenBit(0.9) - 570) < 0.5)
    }

    @Test func theCurveRisesWithoutAJumpAndStaysInRange() {
        let joint = FLog2.cut1
        #expect(abs(FLog2.encode(joint - 1e-9) - FLog2.encode(joint + 1e-9)) < 1e-5)
        var last = -1.0
        for step in 0...400 {
            let code = FLog2.encode(Double(step) / 40)
            #expect(code >= last && (0...1).contains(code))
            last = code
        }
        #expect(FLog2.encode(-1) == 0, "the data sheet keeps the code in 0…1")
        #expect(FLog2.encode(1_000) == 1)
    }

    @Test func theDisplayCurveRoundTripsAndMatchesSRGB() {
        for code in stride(from: 0.0, through: 1.0, by: 0.05) {
            #expect(abs(DisplayCurve.encode(DisplayCurve.decode(code)) - code) < 1e-9)
        }
        #expect(abs(DisplayCurve.decode(0.5) - 0.2140) < 0.0005)
    }

    @Test func aWhitePointStaysWhiteWhicheverGamutItIsIn() {
        let all: [Gamut] = [.displayP3, .rec709, .fGamut]
        for from in all {
            for to in all {
                let white = from.matrix(to: to) * SIMD3<Double>(1, 1, 1)
                #expect(abs(white.x - 1) < 1e-9 && abs(white.y - 1) < 1e-9 && abs(white.z - 1) < 1e-9)
            }
        }
    }

    @Test func aGamutRoundTripsToItself() {
        let there = Gamut.displayP3.matrix(to: .fGamut)
        let back = Gamut.fGamut.matrix(to: .displayP3)
        let colour = SIMD3<Double>(0.7, 0.2, 0.4)
        let again = back * (there * colour)
        #expect(abs(again.x - 0.7) < 1e-9 && abs(again.y - 0.2) < 1e-9 && abs(again.z - 0.4) < 1e-9)
    }

    /// The sRGB to Display P3 matrix as it is published, which checks the primaries and the way they are combined.
    @Test func rec709ToDisplayP3IsThePublishedMatrix() {
        let matrix = Gamut.rec709.matrix(to: .displayP3)
        let expected: [[Double]] = [
            [0.822462, 0.177538, 0], [0.033194, 0.966806, 0], [0.017083, 0.072397, 0.910520],
        ]
        for row in 0..<3 {
            for column in 0..<3 { #expect(abs(matrix[column][row] - expected[row][column]) < 0.0005) }
        }
    }

    @Test func fGamutIsWiderThanDisplayP3InGreenAndRed() {
        let green = Gamut.displayP3.matrix(to: .fGamut).inverse * SIMD3<Double>(0, 1, 0)
        #expect(green.y > 1, "F-Gamut green is beyond Display P3 green, so it needs more than all of it")
        let red = Gamut.rec709.matrix(to: .fGamut) * SIMD3<Double>(1, 0, 0)
        #expect(red.x < 1 && red.x > 0 && red.y > 0, "sRGB red is inside F-Gamut")
    }
}
