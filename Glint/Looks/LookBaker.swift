import Foundation
import simd

/// Turns a table made for a log input into an ordinary Glint table. Such a table (Fujifilm's F-Log2 looks, say) expects
/// log footage and writes Rec.709, which is neither what the develop produces nor what the HEIC holds. Each point of a
/// new cube is a Display P3 colour as the develop makes it; it is taken through the log curve, looked up in the
/// original, and brought back to Display P3. Core Image then applies the result like any look of Glint's own.
enum LookBaker {
    static let size = 49

    /// The table to hand to `CIImage.applying(_:in:)`, and the space to read it in.
    static func prepared(_ table: LookTable, for space: InputSpace) -> (table: LookTable, space: InputSpace) {
        guard space.isLog, table.isConsistent else { return (table, space) }
        return (bake(table), .glintNeutral)
    }

    private static func bake(_ table: LookTable) -> LookTable {
        let lookup = Lookup(table)
        let intoLog = Gamut.displayP3.matrix(to: .fGamut)
        let outOfRec709 = Gamut.rec709.matrix(to: .displayP3)
        let last = Double(size - 1)
        var values = [Float](repeating: 1, count: size * size * size * 4)
        var index = 0
        for blue in 0..<size {
            for green in 0..<size {
                for red in 0..<size {
                    let code = SIMD3<Double>(Double(red), Double(green), Double(blue)) / last
                    let scene = intoLog * code.mapped(DisplayCurve.decode)
                    let logged = scene.mapped { FLog2.encode(max($0, 0) * FLog2.reflectionPerLinear) }
                    let styled = outOfRec709 * lookup(logged).mapped(DisplayCurve.decode)
                    let result = styled.mapped { DisplayCurve.encode(min(max($0, 0), 1)) }
                    values[index] = Float(result.x)
                    values[index + 1] = Float(result.y)
                    values[index + 2] = Float(result.z)
                    index += 4
                }
            }
        }
        let data = values.withUnsafeBytes { Data($0) }
        return LookTable(title: table.title, domain: 0...1, body: .cube(size: size, data: data))
    }
}

/// Reads a table at any colour, the way Core Image would: a cube is interpolated between its eight nearest entries,
/// a curve between its two, with the input scaled over the table's domain first.
private struct Lookup {
    let table: LookTable
    let values: [Float]

    init(_ table: LookTable) {
        self.table = table
        values = table.data.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
    }

    func callAsFunction(_ rgb: SIMD3<Double>) -> SIMD3<Double> {
        let low = Double(table.domain.lowerBound)
        let span = Double(table.domain.upperBound) - low
        let scaled = rgb.mapped { min(max(($0 - low) / span, 0), 1) }
        switch table.body {
        case .cube(let size, _): return cube(scaled, size: size)
        case .curve(let count, _): return curve(scaled, count: count)
        }
    }

    private func curve(_ position: SIMD3<Double>, count: Int) -> SIMD3<Double> {
        var result = SIMD3<Double>(repeating: 0)
        for channel in 0..<3 {
            let at = position[channel] * Double(count - 1)
            let lower = min(Int(at), count - 2)
            let fraction = at - Double(lower)
            let from = Double(values[lower * 3 + channel])
            let to = Double(values[(lower + 1) * 3 + channel])
            result[channel] = from + (to - from) * fraction
        }
        return result
    }

    private func cube(_ position: SIMD3<Double>, size: Int) -> SIMD3<Double> {
        let at = position * Double(size - 1)
        let base = SIMD3<Int>(
            min(Int(at.x), size - 2), min(Int(at.y), size - 2), min(Int(at.z), size - 2))
        let fraction = at - SIMD3<Double>(Double(base.x), Double(base.y), Double(base.z))
        var result = SIMD3<Double>(repeating: 0)
        for corner in 0..<8 {
            let step = SIMD3<Int>(corner & 1, (corner >> 1) & 1, (corner >> 2) & 1)
            let weight =
                (step.x == 1 ? fraction.x : 1 - fraction.x) * (step.y == 1 ? fraction.y : 1 - fraction.y)
                * (step.z == 1 ? fraction.z : 1 - fraction.z)
            let entry = ((base.z + step.z) * size + base.y + step.y) * size + base.x + step.x
            let offset = entry * 4
            result +=
                weight * SIMD3<Double>(Double(values[offset]), Double(values[offset + 1]), Double(values[offset + 2]))
        }
        return result
    }
}
