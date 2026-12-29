import CoreGraphics
import CoreVideo
import Foundation
import simd

/// What the viewfinder shows in PHOTO: the picture as the photo will be exposed, or the camera's own preview.
enum PreviewStyle: String, CaseIterable, Sendable, Codable {
    case photo, camera

    var title: String {
        switch self {
        case .photo: "Photo"
        case .camera: "Camera"
        }
    }

    var spoken: String {
        switch self {
        case .photo: "As the photo will be exposed"
        case .camera: "The camera's own preview"
        }
    }
}

/// Undoes the camera's tone mapping, so the viewfinder is as bright as the plain develop of a photo taken now.
///
/// The camera maps each preview frame's tones to suit the scene, which hides most of an exposure change: over the six
/// stops from −3 to +3 a photo's average went from 41 to 238 of 255 while the preview's went from 134 to 212. The
/// curve is the same all over a frame, and colours keep their hue, so brightness is all there is to put right. The
/// light meter still says how far the exposure is from its target, and a photo on target has a known average, so each
/// frame goes through a typical curve and is then scaled until its average is what the meter says it should be.
///
/// Measured on an iPhone 15 Pro (`PreviewMatchMeasurement`): over three indoor scenes, three lenses and −3 to +3
/// stops the typical error fell from 43 to 10 of 255.
enum DevelopMatch {
    /// The light meter's reading, and where in the frame it was taken.
    struct Meter: Equatable, Sendable {
        /// Stops from the exposure the camera would choose with no compensation.
        var offset: Float = 0
        var point = CGPoint(x: 0.5, y: 0.5)  // 0…1 of the frame as the sensor delivers it

        /// The device measures from its compensated target, so the compensation is added back.
        init(targetOffset: Float, bias: Float, point: CGPoint) {
            offset = targetOffset + bias
            self.point = point
        }

        init() {}
    }

    /// The linear average, as the meter weighs it, of a photo that's exactly on target.
    static let averageOnTarget: Float = 0.236
    /// The meter gives this share of its weight to a spot around its point, and the rest to the whole frame.
    static let spotShare: Float = 0.5
    /// The spot's radius (one standard deviation), as a fraction of the frame's width.
    static let spotRadius: Float = 0.12

    /// The develop's brightness for a preview brightness, both 0…1 and display-encoded, on a frame exposed on target.
    static let measured: [SIMD2<Float>] = [
        [0, 0], [0.03, 0.110], [0.06, 0.135], [0.13, 0.186], [0.18, 0.214], [0.23, 0.248], [0.28, 0.275],
        [0.33, 0.310], [0.38, 0.344], [0.42, 0.371], [0.48, 0.403], [0.53, 0.431], [0.57, 0.462], [0.62, 0.492],
        [0.68, 0.527], [0.73, 0.557], [0.78, 0.586], [0.83, 0.625], [0.88, 0.668], [0.925, 0.724], [0.966, 0.801],
        [1, 1],
    ]

    /// `measured` for each of a frame's 256 luma levels, in linear light: what the shader looks up.
    static let curve: [Float] = (0...255).map { level in
        let x = Float(level) / 255
        let upper = max(1, measured.firstIndex { $0.x >= x } ?? measured.count - 1)
        let from = measured[upper - 1], to = measured[upper]
        let code = from.y + (to.y - from.y) * (x - from.x) / (to.x - from.x)
        return Float(DisplayCurve.decode(Double(code)))
    }

    /// How much of each linear primary makes up brightness in Display P3, the space the photo is developed in.
    static let luminanceWeights: SIMD3<Float> = {
        let toXYZ = Gamut.displayP3.toXYZ
        return SIMD3(Float(toXYZ[0].y), Float(toXYZ[1].y), Float(toXYZ[2].y))
    }()

    private static let columns = 84, rows = 63  // sample points: plenty for an average, on every frame

    /// What to scale `curve` by for this frame. Uses the whole frame whatever the lens keeps of it, as the meter does.
    /// Nil if the buffer has no readable luma plane.
    static func gain(for pixelBuffer: CVPixelBuffer, meter: Meter) -> Float? {
        guard CVPixelBufferGetPlaneCount(pixelBuffer) > 0,
            CVPixelBufferLockBaseAddress(pixelBuffer, .readOnly) == kCVReturnSuccess
        else { return nil }
        defer { CVPixelBufferUnlockBaseAddress(pixelBuffer, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddressOfPlane(pixelBuffer, 0) else { return nil }
        let luma = base.assumingMemoryBound(to: UInt8.self)
        let width = CVPixelBufferGetWidthOfPlane(pixelBuffer, 0)
        let height = CVPixelBufferGetHeightOfPlane(pixelBuffer, 0)
        let bytesPerRow = CVPixelBufferGetBytesPerRowOfPlane(pixelBuffer, 0)

        let across = spotWeights(columns, centre: Float(meter.point.x), length: 1)
        let down = spotWeights(rows, centre: Float(meter.point.y), length: Float(height) / Float(width))
        var sum: Float = 0, spot: Float = 0, spotWeight: Float = 0
        for row in 0..<rows {
            let line = luma + (2 * row + 1) * height / (2 * rows) * bytesPerRow
            for column in 0..<columns {
                let value = curve[Int(line[(2 * column + 1) * width / (2 * columns)])]
                let weight = across[column] * down[row]
                sum += value
                spot += value * weight
                spotWeight += weight
            }
        }
        let average =
            spotShare * spot / max(spotWeight, .leastNormalMagnitude)
            + (1 - spotShare) * sum / Float(rows * columns)
        return averageOnTarget * exp2(meter.offset) / max(average, darkest)
    }

    /// A covered lens averages nothing; this keeps the scale finite.
    private static let darkest: Float = 1e-4

    /// The spot's weight at each of `count` samples along one side, `length` frame widths long.
    private static func spotWeights(_ count: Int, centre: Float, length: Float) -> [Float] {
        (0..<count).map { index in
            let distance = ((Float(index) + 0.5) / Float(count) - centre) * length / spotRadius
            return exp(-distance * distance / 2)
        }
    }
}
