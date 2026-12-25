import CoreGraphics
import CoreVideo
import Metal

extension ViewfinderRenderer {
    /// The whole factor a frame is shrunk by.
    static func scale(width: Int, height: Int) -> Int {
        max(1, (max(width, height) + targetSize - 1) / targetSize)
    }

    /// Magnified, a mask texel this many screen pixels across or more is a heavy enough line by itself.
    static let heavyTexel: Float = 1.5

    /// How many texels to thicken outlines by. Magnified at 1:1 a texel is still only a screen pixel, so it takes
    /// the chosen weight like the unmagnified picture.
    static func outlineReach(_ lines: PeakingLines, zoom: Float, screenPixelsPerTexel: Float) -> Float {
        zoom > 1 && screenPixelsPerTexel >= heavyTexel ? 0 : lines.reach
    }

    /// The upright picture's size as a fraction of the view when fitted inside it (like `.resizeAspect`).
    static func fitScale(frameWidth: Int, frameHeight: Int, viewSize: CGSize) -> SIMD2<Float> {
        let picture = Float(frameHeight) / Float(frameWidth)  // upright: the landscape frame turned
        let view = Float(viewSize.width / viewSize.height)
        return picture > view ? SIMD2(1, view / picture) : SIMD2(picture / view, 1)
    }

    /// The frame's YCbCr matrix as Viewfinder.metal takes it, which subtracts green's two terms.
    static func matrix(for pixelBuffer: CVPixelBuffer) -> SIMD4<Float> {
        let m = YCbCrMatrix.of(pixelBuffer)
        return SIMD4(m.crToRed, -m.cbToGreen, -m.crToGreen, m.cbToBlue)
    }
}

extension MTLComputeCommandEncoder {
    /// One compute pass: `pipeline` with `textures` bound from index 0 in order, a thread per texel of `size`.
    /// Bytes and buffers are bound beforehand; Metal keeps them across pipeline changes.
    func run(_ pipeline: any MTLComputePipelineState, _ textures: [any MTLTexture], over size: MTLSize) {
        bind(pipeline, textures)
        dispatchThreads(size, threadsPerThreadgroup: threadgroup)
    }

    /// The same, in whole threadgroups, for kernels that sum over each one.
    func run(_ pipeline: any MTLComputePipelineState, _ textures: [any MTLTexture], groups: MTLSize) {
        bind(pipeline, textures)
        dispatchThreadgroups(groups, threadsPerThreadgroup: threadgroup)
    }

    /// The tiles Viewfinder.metal's edge kernel sums over are this size too.
    private var threadgroup: MTLSize { MTLSize(width: 16, height: 16, depth: 1) }

    private func bind(_ pipeline: any MTLComputePipelineState, _ textures: [any MTLTexture]) {
        setComputePipelineState(pipeline)
        for (index, texture) in textures.enumerated() { setTexture(texture, index: index) }
    }
}
