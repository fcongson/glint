import Foundation
import simd

/// A look's table squeezed small enough to hand to the Lock Screen camera, at some cost in colour. A look is mostly
/// smooth, so what's kept is the low-frequency cosine terms of its difference from no look, finely or coarsely
/// rounded to fit. The grey scale is kept as it is beside them, because a cast on neutrals shows before anything else.
enum PackedLook {
    /// Points along each side of the table that is packed and unpacked. A smaller table keeps its own size.
    static let largestSide = 33
    /// How far from neutral, as the spread between a colour's channels, the grey scale's correction still reaches.
    static let greyReach: Float = 0.35

    private static let version: UInt8 = 1
    private static let headerBytes = 12
    private static let orders = 6...18  // how many cosine terms are kept: those whose indices add up to less
    private static let steps: [Float] = [0.01, 0.015, 0.02, 0.03, 0.045, 0.06, 0.09, 0.13]

    /// The closest copy of `table` that takes at most `budget` bytes; nil if none does.
    static func pack(_ table: LookTable, budget: Int) -> Data? {
        let side = min(table.cubeSize ?? largestSide, largestSide)
        let values = sample(table, side: side)
        let residual = values.indices.map { toYCoCg(values[$0] - identity($0, side: side)) }
        let kept = min(orders.upperBound, side)
        let terms = transform(residual, side: side, to: kept, matrix: cosines(terms: kept, points: side))
        let total = residual.reduce(0) { $0 + simd_length_squared($1) }
        let grey = (0..<side).flatMap { (point: Int) -> [UInt8] in bytes(values[point * (side * side + side + 1)]) }

        var best: (error: Float, data: Data)?
        for order in min(orders.lowerBound, kept)...kept {
            let indices = indices(order: order, side: kept)
            for (stepIndex, step) in steps.enumerated() {
                var error = total  // what's dropped, plus what rounding changes: the transform keeps lengths
                var numbers = [SIMD3<Int32>]()
                for index in indices {
                    let size = step * (1 + Float(index.order) / 6)
                    let rounded = (terms[index.offset] / size).rounded(.toNearestOrEven)
                    numbers.append(SIMD3<Int32>(rounded))
                    error +=
                        simd_length_squared(terms[index.offset] - rounded * size)
                        - simd_length_squared(terms[index.offset])
                }
                if let best, best.error <= error { continue }
                guard let body = compress(grey + encode(numbers)), headerBytes + body.count <= budget else { continue }
                var data = Data([version, UInt8(side), UInt8(order), UInt8(stepIndex)])
                for bound in [table.domain.lowerBound, table.domain.upperBound] {
                    withUnsafeBytes(of: bound.bitPattern.littleEndian) { data.append(contentsOf: $0) }
                }
                best = (error, data + body)
            }
        }
        return best?.data
    }

    /// The table `data` holds; nil if it isn't one of ours or is damaged.
    static func unpack(_ data: Data) -> LookTable? {
        let bytes = [UInt8](data)
        guard bytes.count > headerBytes, bytes[0] == version else { return nil }
        let side = Int(bytes[1]), order = Int(bytes[2]), stepIndex = Int(bytes[3])
        guard (2...largestSide).contains(side), (1...min(orders.upperBound, side)).contains(order),
            steps.indices.contains(stepIndex)
        else { return nil }
        let bounds = [4, 8].map { start in
            Float(bitPattern: (0..<4).reduce(UInt32(0)) { $0 | UInt32(bytes[start + $1]) << (8 * $1) })
        }
        guard bounds[0] < bounds[1],
            let body = try? (Data(bytes[headerBytes...]) as NSData).decompressed(using: .zlib) as Data,
            body.count > side * 3
        else { return nil }

        let kept = min(orders.upperBound, side)
        let indices = indices(order: order, side: kept)
        guard let numbers = decode([UInt8](body.dropFirst(side * 3)), count: indices.count) else { return nil }
        var terms = [SIMD3<Float>](repeating: .zero, count: kept * kept * kept)
        for (index, number) in zip(indices, numbers) {
            terms[index.offset] = SIMD3<Float>(number) * steps[stepIndex] * (1 + Float(index.order) / 6)
        }
        let back = transform(terms, side: kept, to: side, matrix: cosines(terms: kept, points: side).transposed)
        var values = back.indices.map { simd_clamp(identity($0, side: side) + fromYCoCg(back[$0]), .zero, .one) }
        anchor(&values, side: side, to: [UInt8](body.prefix(side * 3)))

        let floats = values.flatMap { (colour: SIMD3<Float>) -> [Float] in [colour.x, colour.y, colour.z, 1] }
        return LookTable(
            title: nil, domain: bounds[0]...bounds[1],
            body: .cube(size: side, data: floats.withUnsafeBytes { Data($0) }))
    }

    /// How far the copy in `data` is from `table` once each is made ready for `space`: the mean difference over a
    /// spread of colours, in code values out of 255.
    static func drift(of data: Data, from table: LookTable, for space: InputSpace) -> Double? {
        guard let copy = unpack(data) else { return nil }
        let original = LookLookup(LookBaker.prepared(table, for: space).table)
        let packed = LookLookup(LookBaker.prepared(copy, for: space).table)
        let points = 9
        let total = (0..<points * points * points).reduce(0.0) { sum, index in
            let at = SIMD3<Double>(identity(index, side: points))
            return sum + simd_reduce_add(simd_abs(original(at) - packed(at))) / 3
        }
        return total / Double(points * points * points) * 255
    }

    /// Pulls the neutral axis back to the original's, fading out as colours saturate.
    private static func anchor(_ values: inout [SIMD3<Float>], side: Int, to grey: [UInt8]) {
        let corrections = (0..<side).map { point in
            let exact = SIMD3<Float>(Float(grey[point * 3]), Float(grey[point * 3 + 1]), Float(grey[point * 3 + 2]))
            return exact / 255 - values[point * (side * side + side + 1)]
        }
        for index in values.indices {
            let colour = identity(index, side: side)
            let weight = max(1 - (colour.max() - colour.min()) / greyReach, 0)
            guard weight > 0 else { continue }
            let at = (colour.x + colour.y + colour.z) / 3 * Float(side - 1)
            let lower = min(Int(at), side - 2)
            let correction = simd_mix(
                corrections[lower], corrections[lower + 1], SIMD3<Float>(repeating: at - Float(lower)))
            values[index] = simd_clamp(values[index] + correction * weight * weight, .zero, .one)
        }
    }

    /// The table read at `side` points along each axis, red varying fastest.
    private static func sample(_ table: LookTable, side: Int) -> [SIMD3<Float>] {
        let lookup = LookLookup(table)
        let low = Double(table.domain.lowerBound), span = Double(table.domain.upperBound) - low
        return (0..<side * side * side).map { index in
            let at = SIMD3<Double>(identity(index, side: side)) * span + low
            return simd_clamp(SIMD3<Float>(lookup(at)), .zero, .one)
        }
    }

    private static func identity(_ index: Int, side: Int) -> SIMD3<Float> {
        SIMD3<Float>(Float(index % side), Float(index / side % side), Float(index / side / side)) / Float(side - 1)
    }

    private static func toYCoCg(_ c: SIMD3<Float>) -> SIMD3<Float> {
        SIMD3(c.x / 4 + c.y / 2 + c.z / 4, (c.x - c.z) / 2, -c.x / 4 + c.y / 2 - c.z / 4)
    }

    private static func fromYCoCg(_ c: SIMD3<Float>) -> SIMD3<Float> {
        SIMD3(c.x + c.y - c.z, c.x + c.z, c.x - c.y - c.z)
    }

    private struct Matrix {
        let rows: Int
        let columns: Int
        var values: [Float]

        var transposed: Matrix {
            var result = Matrix(rows: columns, columns: rows, values: values)
            for row in 0..<rows {
                for column in 0..<columns { result.values[column * rows + row] = values[row * columns + column] }
            }
            return result
        }
    }

    /// The first `terms` rows of the orthonormal DCT-II over `points` points.
    private static func cosines(terms: Int, points: Int) -> Matrix {
        let values = (0..<terms).flatMap { term in
            (0..<points).map { point in
                let angle = Float.pi * Float((2 * point + 1) * term) / Float(2 * points)
                return cos(angle) * (Float(term == 0 ? 1 : 2) / Float(points)).squareRoot()
            }
        }
        return Matrix(rows: terms, columns: points, values: values)
    }

    /// Applies `matrix` along each of a cube's three axes, taking it from `side` to `newSide` along each.
    private static func transform(_ cube: [SIMD3<Float>], side: Int, to newSide: Int, matrix: Matrix)
        -> [SIMD3<Float>]
    {
        var current = cube
        var lengths = [side, side, side]
        for axis in 0..<3 {
            let stride = lengths[..<axis].reduce(1, *)
            var next = lengths
            next[axis] = newSide
            var result = [SIMD3<Float>](repeating: .zero, count: next.reduce(1, *))
            for index in result.indices {
                let below = index % stride
                let row = index / stride % newSide
                let start = below + index / stride / newSide * stride * side
                var sum = SIMD3<Float>.zero
                for column in 0..<side {
                    sum += matrix.values[row * matrix.columns + column] * current[start + column * stride]
                }
                result[index] = sum
            }
            current = result
            lengths = next
        }
        return current
    }

    /// The kept terms, smoothest first: the same order both ways, so only the numbers are stored.
    private static func indices(order: Int, side: Int) -> [(offset: Int, order: Int)] {
        (0..<side * side * side)
            .map { (offset: $0, order: $0 % side + $0 / side % side + $0 / side / side) }
            .filter { $0.order < order }
            .sorted { ($0.order, $0.offset) < ($1.order, $1.offset) }
    }

    /// Each channel in turn, small numbers in one byte.
    private static func encode(_ numbers: [SIMD3<Int32>]) -> [UInt8] {
        var bytes = [UInt8]()
        for channel in 0..<3 {
            for number in numbers {
                var value = UInt32(bitPattern: (number[channel] << 1) ^ (number[channel] >> 31))
                while value >= 128 {
                    bytes.append(UInt8(value & 127 | 128))
                    value >>= 7
                }
                bytes.append(UInt8(value))
            }
        }
        return bytes
    }

    private static func decode(_ bytes: [UInt8], count: Int) -> [SIMD3<Int32>]? {
        var numbers = [SIMD3<Int32>](repeating: .zero, count: count)
        var next = bytes.makeIterator()
        for channel in 0..<3 {
            for index in 0..<count {
                var value: UInt32 = 0, shift: UInt32 = 0
                repeat {
                    guard let byte = next.next(), shift < 32 else { return nil }
                    value |= UInt32(byte & 127) << shift
                    shift += 7
                    if byte < 128 { break }
                } while true
                numbers[index][channel] = Int32(bitPattern: value >> 1) ^ -Int32(value & 1)
            }
        }
        return numbers
    }

    private static func bytes(_ colour: SIMD3<Float>) -> [UInt8] {
        [colour.x, colour.y, colour.z].map { UInt8(($0 * 255).rounded()) }
    }

    private static func compress(_ bytes: [UInt8]) -> Data? {
        try? (Data(bytes) as NSData).compressed(using: .zlib) as Data
    }
}
