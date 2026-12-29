import CoreGraphics
import CoreVideo
import Foundation
import Testing
import simd

@testable import Glint

/// The photo's exposure in the viewfinder: how each frame is scaled from the light meter, and the shader that does it.
@Suite("Develop match")
struct DevelopMatchTests {
    private static let width = 168, height = 126

    private func frame(cb: UInt8 = 128, cr: UInt8 = 128, _ luma: (Int, Int) -> UInt8) throws -> CVPixelBuffer {
        var created: CVPixelBuffer?
        CVPixelBufferCreate(
            nil, Self.width, Self.height, kCVPixelFormatType_420YpCbCr8BiPlanarFullRange, nil, &created)
        let buffer = try #require(created)
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        let base = try #require(CVPixelBufferGetBaseAddressOfPlane(buffer, 0)).assumingMemoryBound(to: UInt8.self)
        let row = CVPixelBufferGetBytesPerRowOfPlane(buffer, 0)
        for y in 0..<Self.height { for x in 0..<Self.width { base[y * row + x] = luma(x, y) } }
        return buffer
    }

    private func meter(_ offset: Float, at point: CGPoint = CGPoint(x: 0.5, y: 0.5)) -> DevelopMatch.Meter {
        DevelopMatch.Meter(targetOffset: offset, bias: 0, point: point)
    }

    @Test func theCurveRisesFromBlackToWhite() {
        #expect(DevelopMatch.curve.count == 256)
        #expect(DevelopMatch.curve.first == 0 && DevelopMatch.curve.last == 1)
        #expect(zip(DevelopMatch.curve, DevelopMatch.curve.dropFirst()).allSatisfy { $0 < $1 })
    }

    /// However the camera brightened the frame, on target it comes out at the photo's average.
    @Test(arguments: [UInt8(60), 130, 200])
    func anEvenFrameOnTargetComesOutAtThePhotosAverage(level: UInt8) throws {
        let gain = try #require(DevelopMatch.gain(for: try frame { _, _ in level }, meter: meter(0)))
        #expect(abs(DevelopMatch.curve[Int(level)] * gain - DevelopMatch.averageOnTarget) < 0.001)
    }

    @Test func eachStopOnTheMeterDoublesTheLight() throws {
        let buffer = try frame { x, _ in UInt8(40 + x) }
        let onTarget = try #require(DevelopMatch.gain(for: buffer, meter: meter(0)))
        for stops in [Float(-3), -1, 1, 2] {
            let gain = try #require(DevelopMatch.gain(for: buffer, meter: meter(stops)))
            #expect(abs(gain / onTarget - exp2(stops)) < 0.001)
        }
    }

    /// The device measures from its compensated target, so at +1 a photo is a stop brighter though the meter reads 0.
    @Test func compensationCountsAsExposure() {
        #expect(DevelopMatch.Meter(targetOffset: 0, bias: 1, point: .zero).offset == 1)
        #expect(DevelopMatch.Meter(targetOffset: 0.5, bias: -2, point: .zero).offset == -1.5)
    }

    /// Metered on the bright side, the photo is darker than metered on the dark side.
    @Test func aTappedPointCountsMoreThanTheRest() throws {
        let buffer = try frame { x, _ in x < Self.width / 2 ? 60 : 200 }
        let onDark = try #require(DevelopMatch.gain(for: buffer, meter: meter(0, at: CGPoint(x: 0.2, y: 0.5))))
        let onBright = try #require(DevelopMatch.gain(for: buffer, meter: meter(0, at: CGPoint(x: 0.8, y: 0.5))))
        #expect(onDark > onBright * 1.5)
    }

    @Test func aCoveredLensStaysFinite() throws {
        let gain = try #require(DevelopMatch.gain(for: try frame { _, _ in 0 }, meter: meter(-8)))
        #expect(gain.isFinite && gain > 0)
    }

    // MARK: Shader

    private func drawn(luma: Float, cb: Float = 0.5, cr: Float = 0.5, gain: Float?) throws -> SIMD3<Float> {
        try ViewfinderShader().pixel(luma: luma, cb: cb, cr: cr, gain: gain)
    }

    private func linear(_ code: SIMD3<Float>) -> SIMD3<Float> {
        SIMD3((0..<3).map { Float(DisplayCurve.decode(Double(code[$0]))) })
    }

    @Test(arguments: [(level: 100, gain: Float(1)), (180, 0.25), (40, 2)])
    func greysComeOutOnTheCurveScaledByTheGain(level: Int, gain: Float) throws {
        let grey = try drawn(luma: Float(level) / 255, gain: gain)
        let expected = Float(DisplayCurve.encode(Double(DevelopMatch.curve[level] * gain)))
        #expect(abs(grey - SIMD3(repeating: expected)).max() < 0.004)
    }

    @Test func coloursKeepTheirHueAndTakeTheCurvesBrightness() throws {
        let level = 120
        let before = linear(try drawn(luma: Float(level) / 255, cb: 0.45, cr: 0.6, gain: nil))
        let after = linear(try drawn(luma: Float(level) / 255, cb: 0.45, cr: 0.6, gain: 0.5))
        let ratio = after / before
        #expect(ratio.max() - ratio.min() < 0.01 * ratio.max())
        #expect(abs(simd_dot(after, DevelopMatch.luminanceWeights) - DevelopMatch.curve[level] * 0.5) < 0.002)
    }

    @Test func whatIsBrighterThanThePhotoCanHoldIsWhite() throws {
        #expect(try drawn(luma: 0.9, gain: 8).min() > 0.999)
    }

    @Test func withoutAGainTheFrameIsDrawnAsDelivered() throws {
        #expect(abs(try drawn(luma: 0.4, gain: nil) - SIMD3(repeating: 0.4)).max() < 0.002)
    }
}
