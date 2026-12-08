import CoreVideo
import Metal

/// A camera frame's two planes as textures for the GPU viewfinder, cut down to the lens's crop before anything looks
/// at them, so AF squares, peaking, zebras and the magnifier are sized for the picture that will be taken, not
/// enlarged along with it.
final class FramePlanes {
    struct Planes {
        let retained: [CVMetalTexture]  // the camera's textures, to keep alive until the GPU is done with them
        let luma: any MTLTexture
        let chroma: any MTLTexture
    }

    private let device: any MTLDevice
    private let textureCache: CVMetalTextureCache
    private var copies: (luma: any MTLTexture, chroma: any MTLTexture)?

    init?(device: any MTLDevice) {
        var cache: CVMetalTextureCache?
        guard CVMetalTextureCacheCreate(nil, nil, device, nil, &cache) == kCVReturnSuccess, let cache else {
            return nil
        }
        self.device = device
        textureCache = cache
    }

    /// The luma pixels kept of a `width` × `height` frame. Starts and sizes are even, because the chroma plane has
    /// one sample for each 2 × 2 block of luma.
    static func region(width: Int, height: Int, crop: CentreCrop) -> MTLRegion {
        let kept = crop.rect(in: CGSize(width: width, height: height))
        let even = { (value: CGFloat) in Int(value) / 2 * 2 }
        return MTLRegionMake2D(even(kept.minX), even(kept.minY), even(kept.width), even(kept.height))
    }

    /// The frame's own planes for the whole frame, otherwise copies of the kept part, made on `commandBuffer`.
    func planes(of pixelBuffer: CVPixelBuffer, crop: CentreCrop, on commandBuffer: any MTLCommandBuffer) -> Planes? {
        guard let luma = cameraTexture(pixelBuffer, plane: 0, format: .r8Unorm),
            let chroma = cameraTexture(pixelBuffer, plane: 1, format: .rg8Unorm),
            let lumaTexture = CVMetalTextureGetTexture(luma), let chromaTexture = CVMetalTextureGetTexture(chroma)
        else { return nil }
        guard crop != .whole else {
            copies = nil
            return Planes(retained: [luma, chroma], luma: lumaTexture, chroma: chromaTexture)
        }
        let region = Self.region(width: lumaTexture.width, height: lumaTexture.height, crop: crop)
        let width = region.size.width, height = region.size.height
        if copies?.luma.width != width || copies?.luma.height != height {
            guard let newLuma = texture(lumaTexture.pixelFormat, width: width, height: height),
                let newChroma = texture(chromaTexture.pixelFormat, width: width / 2, height: height / 2)
            else { return nil }
            copies = (newLuma, newChroma)
        }
        guard let copies, let blit = commandBuffer.makeBlitCommandEncoder() else { return nil }
        for (source, copy, divisor) in [(lumaTexture, copies.luma, 1), (chromaTexture, copies.chroma, 2)] {
            blit.copy(
                from: source, sourceSlice: 0, sourceLevel: 0,
                sourceOrigin: MTLOrigin(x: region.origin.x / divisor, y: region.origin.y / divisor, z: 0),
                sourceSize: MTLSize(width: copy.width, height: copy.height, depth: 1), to: copy,
                destinationSlice: 0, destinationLevel: 0, destinationOrigin: MTLOrigin(x: 0, y: 0, z: 0))
        }
        blit.endEncoding()
        return Planes(retained: [luma, chroma], luma: copies.luma, chroma: copies.chroma)
    }

    func release() {
        copies = nil
        CVMetalTextureCacheFlush(textureCache, 0)
    }

    private func cameraTexture(_ pixelBuffer: CVPixelBuffer, plane: Int, format: MTLPixelFormat) -> CVMetalTexture? {
        guard CVPixelBufferGetPlaneCount(pixelBuffer) > plane else { return nil }
        var texture: CVMetalTexture?
        let status = CVMetalTextureCacheCreateTextureFromImage(
            nil, textureCache, pixelBuffer, nil, format,
            CVPixelBufferGetWidthOfPlane(pixelBuffer, plane), CVPixelBufferGetHeightOfPlane(pixelBuffer, plane),
            plane, &texture)
        return status == kCVReturnSuccess ? texture : nil
    }

    private func texture(_ format: MTLPixelFormat, width: Int, height: Int) -> (any MTLTexture)? {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: format, width: width, height: height, mipmapped: false)
        descriptor.usage = .shaderRead
        descriptor.storageMode = .private
        return device.makeTexture(descriptor: descriptor)
    }
}
