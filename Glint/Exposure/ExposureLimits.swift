import Foundation

/// What the active camera and format can do with exposure, for the rulers and for clamping what's restored.
/// A value type with no device in it, so what each ruler offers can be tested.
struct ExposureLimits: Sendable, Equatable {
    var minISO: Float = 25
    var maxISO: Float = 1600
    /// Shortest and longest exposure in seconds. Until a camera reports, the whole ruler.
    var fastestShutter = 1.0 / 8000
    var slowestShutter = 1.0

    var isoStops: [Float] { ExposureScale.isoStops(min: minISO, max: maxISO) }

    /// Shutter speeds the camera can reach. In VIDEO a frame can't be exposed for longer than it lasts, so
    /// `frameRate` also cuts off the slow end.
    func shutterStops(frameRate: Int? = nil) -> [Double] {
        let frame = frameRate.map { 1 / Double($0) } ?? .infinity
        return ExposureScale.shutterStops(fastest: fastestShutter, slowest: min(slowestShutter, frame))
    }
}
