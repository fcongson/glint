import Foundation

/// The discrete stops the manual-control rulers step through, and which of them count as full stops.
/// Pure values with no device or UI state; the device clamps anything its active format can't reach.
enum ExposureScale {
    /// Shutter speeds as 1/x seconds, in conventional 1/3-stop steps.
    static let shutterDenominators: [Double] = [
        8, 10, 13, 15, 20, 25, 30, 40, 50, 60, 80, 100, 125, 160, 200, 250, 320,
        400, 500, 640, 800, 1000, 1250, 1600, 2000, 2500, 3200, 4000, 5000, 6400, 8000,
    ]

    /// ISO in conventional 1/3-stop steps. Use `isoStops(min:max:)` for the range a lens can actually reach.
    static let allISOStops: [Float] = [
        50, 64, 80, 100, 125, 160, 200, 250, 320, 400, 500, 640, 800, 1000, 1250, 1600,
        2000, 2500, 3200, 4000, 5000, 6400, 8000, 10000, 12800, 16000, 20000, 25000, 32000, 40000, 50000,
    ]

    /// White balance runs 2000–10000K in 100K steps.
    static let whiteBalanceKelvins: [Float] = stride(from: 2000, through: 10000, by: 100).map { Float($0) }

    /// Exposure compensation, −3 to +3 in 1/3 stops.
    static let exposureBiasStops: [Float] = (-9...9).map { Float($0) / 3 }

    /// Whole stops of compensation (−3, −2 … +3), counting from the first.
    static func isFullStopBias(index: Int) -> Bool { index.isMultiple(of: 3) }

    /// The ISO stops within a lens's range. Never empty: falls back to the minimum if no conventional stop fits.
    static func isoStops(min: Float, max: Float) -> [Float] {
        let stops = allISOStops.filter { $0 >= min && $0 <= max }
        return stops.isEmpty ? [min] : stops
    }

    /// The shutter stops between the fastest and slowest exposure (seconds) a camera reaches. Never empty: falls
    /// back to the stop nearest the slowest.
    static func shutterStops(fastest: Double, slowest: Double) -> [Double] {
        let stops = shutterDenominators.filter { 1 / $0 >= fastest * 0.999 && 1 / $0 <= slowest * 1.001 }
        return stops.isEmpty ? [nearestShutter(1 / slowest)] : stops
    }

    /// 1/8, 1/15, 1/30 … the stops a whole stop apart, with two steps between.
    static func isFullStopShutter(denominator: Double) -> Bool { fullStopShutters.contains(denominator) }

    private static let fullStopShutters: Set<Double> = [8, 15, 30, 60, 125, 250, 500, 1000, 2000, 4000, 8000]

    /// 50, 100, 200, 400 …
    static func isFullStopISO(_ iso: Float) -> Bool {
        let stops = log2(Double(iso) / 100)
        return abs(stops - stops.rounded()) < 0.1
    }

    /// Every 1000K.
    static func isMajorWhiteBalance(_ kelvin: Float) -> Bool { Int(kelvin).isMultiple(of: 1000) }

    /// Stops are ascending. A value exactly half-way between two stops goes to the higher one, like ordinary rounding.
    static func nearestIndex<T: BinaryFloatingPoint>(of value: T, in stops: [T]) -> Int {
        var best = 0
        for i in stops.indices where abs(stops[i] - value) <= abs(stops[best] - value) {
            best = i
        }
        return best
    }

    static func nearestISO(_ iso: Float) -> Float { nearest(iso, in: allISOStops) }

    static func nearestShutter(_ denominator: Double) -> Double { nearest(denominator, in: shutterDenominators) }

    static func nearest<T: BinaryFloatingPoint>(_ value: T, in stops: [T]) -> T {
        stops.isEmpty ? value : stops[nearestIndex(of: value, in: stops)]
    }
}
