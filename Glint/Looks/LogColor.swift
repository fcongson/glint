import Foundation
import simd

/// A set of RGB primaries and a white point, as the chromaticity coordinates a standard publishes. Matrices are built
/// from these, so what is checked against the standard is the numbers it prints.
struct Gamut: Sendable {
    let red: SIMD2<Double>
    let green: SIMD2<Double>
    let blue: SIMD2<Double>
    let white: SIMD2<Double>

    /// The white point all three gamuts share.
    static let d65: SIMD2<Double> = [0.3127, 0.3290]

    static let displayP3 = Gamut(
        red: [0.680, 0.320], green: [0.265, 0.690], blue: [0.150, 0.060], white: Gamut.d65)
    static let rec709 = Gamut(
        red: [0.640, 0.330], green: [0.300, 0.600], blue: [0.150, 0.060], white: Gamut.d65)
    /// Fujifilm's gamut for F-Log and F-Log2 (F-Log2 Data Sheet, section 3).
    static let fGamut = Gamut(
        red: [0.708, 0.292], green: [0.170, 0.797], blue: [0.131, 0.046], white: Gamut.d65)

    /// Linear RGB to CIE XYZ.
    var toXYZ: simd_double3x3 {
        let primaries = simd_double3x3(columns: (Self.xyz(red), Self.xyz(green), Self.xyz(blue)))
        let weights = primaries.inverse * Self.xyz(white)
        return simd_double3x3(
            columns: (
                primaries.columns.0 * weights.x, primaries.columns.1 * weights.y, primaries.columns.2 * weights.z
            ))
    }

    /// Linear RGB in this gamut to linear RGB in `other`. All the gamuts here share a D65 white, so none needs
    /// adapting.
    func matrix(to other: Gamut) -> simd_double3x3 { other.toXYZ.inverse * toXYZ }

    private static func xyz(_ chromaticity: SIMD2<Double>) -> SIMD3<Double> {
        [chromaticity.x / chromaticity.y, 1, (1 - chromaticity.x - chromaticity.y) / chromaticity.y]
    }
}

/// Fujifilm's F-Log2 curve, as printed in the F-Log2 Data Sheet Ver.1.1 (section 2-3). Input is scene-linear
/// reflection, where 1 is a perfect white and 0.18 middle grey; output is the 0…1 code value.
enum FLog2 {
    static let a = 5.555556
    static let b = 0.064829
    static let c = 0.245281
    static let d = 0.384316
    static let e = 8.799461
    static let f = 0.092864
    static let cut1 = 0.000889

    /// How much reflection one unit of the develop's linear light stands for. At 1, 0.18 in the develop is the 18%
    /// grey the curve is built around. The phone exposes brighter than a Fujifilm camera would, so this is 1.5,
    /// chosen on daylight photos: it brings the midtones close to the plain develop. Raising it further brightens
    /// everything but the highlights only creep up, because the tables' roll-off ends near 7 times white.
    static let reflectionPerLinear = 1.5

    static func encode(_ reflection: Double) -> Double {
        let code = reflection >= cut1 ? c * log10(a * reflection + b) + d : e * reflection + f
        return min(max(code, 0), 1)
    }
}

/// The curve Display P3 and sRGB share, and the one a look's output is taken to use: a table's tones come out as
/// the table wrote them, and only its colours are moved between gamuts.
enum DisplayCurve {
    static func decode(_ code: Double) -> Double {
        code <= 0.04045 ? code / 12.92 : pow((code + 0.055) / 1.055, 2.4)
    }

    static func encode(_ linear: Double) -> Double {
        linear <= 0.0031308 ? linear * 12.92 : 1.055 * pow(linear, 1 / 2.4) - 0.055
    }
}

extension SIMD3 where Scalar == Double {
    func mapped(_ transform: (Double) -> Double) -> SIMD3<Double> {
        [transform(x), transform(y), transform(z)]
    }
}
