import CoreVideo
import Metal
import Testing

@testable import Glint

struct FramePlanesTests {
    @Test func twoTimesKeepsTheMiddleOfTheFrame() {
        let region = FramePlanes.region(width: 4032, height: 3024, crop: CentreCrop(factor: 2))
        #expect(region.origin.x == 1008)
        #expect(region.origin.y == 756)
        #expect(region.size.width == 2016)
        #expect(region.size.height == 1512)
    }

    @Test func theRegionStaysOnWholeChromaSamples() {
        let region = FramePlanes.region(width: 1442, height: 1082, crop: CentreCrop(factor: 2))
        for value in [region.origin.x, region.origin.y, region.size.width, region.size.height] {
            #expect(value.isMultiple(of: 2))
        }
    }

    /// Runs the copy on the GPU: bright only in the middle half, so the cropped luma is bright throughout.
    @Test func theCroppedPlanesHoldTheMiddleOfTheFrame() throws {
        let device = try #require(MTLCreateSystemDefaultDevice())
        let framePlanes = try #require(FramePlanes(device: device))
        let commandBuffer = try #require(device.makeCommandQueue()?.makeCommandBuffer())
        let frame = try frame(width: 64, height: 48) { x, y in
            (16..<48).contains(x) && (12..<36).contains(y) ? 200 : 20
        }
        let planes = try #require(framePlanes.planes(of: frame, crop: CentreCrop(factor: 2), on: commandBuffer))
        #expect(planes.chroma.width == 16)
        #expect(planes.chroma.height == 12)

        let readback = try #require(device.makeBuffer(length: 32 * 24, options: .storageModeShared))
        let blit = try #require(commandBuffer.makeBlitCommandEncoder())
        blit.copy(
            from: planes.luma, sourceSlice: 0, sourceLevel: 0, sourceOrigin: MTLOrigin(x: 0, y: 0, z: 0),
            sourceSize: MTLSize(width: 32, height: 24, depth: 1), to: readback, destinationOffset: 0,
            destinationBytesPerRow: 32, destinationBytesPerImage: 32 * 24)
        blit.endEncoding()
        commandBuffer.commit()
        withExtendedLifetime(planes) { commandBuffer.waitUntilCompleted() }

        let bytes = UnsafeBufferPointer(
            start: readback.contents().bindMemory(to: UInt8.self, capacity: 32 * 24), count: 32 * 24)
        #expect(bytes.allSatisfy { $0 == 200 })
    }

    private func frame(width: Int, height: Int, luma value: (Int, Int) -> UInt8) throws -> CVPixelBuffer {
        let attributes: [String: Any] = [
            kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any](),
            kCVPixelBufferMetalCompatibilityKey as String: true,
        ]
        var created: CVPixelBuffer?
        CVPixelBufferCreate(
            nil, width, height, kCVPixelFormatType_420YpCbCr8BiPlanarFullRange, attributes as CFDictionary, &created)
        let buffer = try #require(created)
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        let base = try #require(CVPixelBufferGetBaseAddressOfPlane(buffer, 0)).assumingMemoryBound(to: UInt8.self)
        let bytesPerRow = CVPixelBufferGetBytesPerRowOfPlane(buffer, 0)
        for y in 0..<height {
            for x in 0..<width { base[y * bytesPerRow + x] = value(x, y) }
        }
        return buffer
    }
}
