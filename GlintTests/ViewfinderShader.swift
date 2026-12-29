import Foundation
import Metal
import Testing
import simd

@testable import Glint

/// Draws through the viewfinder's own shader into a picture that can be read back.
struct ViewfinderShader {
    private let device: any MTLDevice
    private let commandQueue: any MTLCommandQueue
    private let pipeline: any MTLRenderPipelineState

    init() throws {
        device = try #require(MTLCreateSystemDefaultDevice())
        commandQueue = try #require(device.makeCommandQueue())
        let library = try device.makeDefaultLibrary(bundle: Bundle(for: ViewfinderRenderer.self))
        let descriptor = MTLRenderPipelineDescriptor()
        descriptor.vertexFunction = library.makeFunction(name: "viewfinderVertex")
        descriptor.fragmentFunction = library.makeFunction(name: "viewfinderFragment")
        descriptor.colorAttachments[0].pixelFormat = .rgba32Float
        pipeline = try device.makeRenderPipelineState(descriptor: descriptor)
    }

    /// A viewfinder look that has finished loading.
    func loaded(_ look: Look, tables: LookTables = .shared) async throws -> ViewfinderLook {
        let shown = try ViewfinderLook(device: device, tables: tables)
        shown.set(look)
        for _ in 0..<2000 where !shown.isShown { try await Task.sleep(for: .milliseconds(10)) }
        try #require(shown.isShown)
        return shown
    }

    /// One colour, 0…1.
    func pixel(
        luma: Float, cb: Float = 0.5, cr: Float = 0.5, gain: Float?, look: ViewfinderLook? = nil
    ) throws -> SIMD3<Float> {
        let planes = Planes(width: 1, height: 1, luma: [luma], chromaWidth: 1, chromaHeight: 1, chroma: [cb, cr])
        return try #require(draw(planes, matrix: .rec709, gain: gain, look: look).first)
    }

    /// A frame's planes, 0…1, as the camera delivers them: chroma at its own size, Cb and Cr in turn.
    struct Planes {
        let width: Int, height: Int
        let luma: [Float]
        let chromaWidth: Int, chromaHeight: Int
        let chroma: [Float]
    }

    /// The whole frame upright, one pixel for each of the frame's.
    func draw(_ planes: Planes, matrix m: YCbCrMatrix, gain: Float?, look: ViewfinderLook? = nil) throws
        -> [SIMD3<Float>]
    {
        let width = planes.height, height = planes.width  // turned a quarter
        let out = try texture(.rgba32Float, width, height, .renderTarget)
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = out
        pass.colorAttachments[0].storeAction = .store
        let commands = try #require(commandQueue.makeCommandBuffer())
        let encoder = try #require(commands.makeRenderCommandEncoder(descriptor: pass))
        var uniforms = ViewfinderUniforms(
            scale: SIMD2(1, 1), matrix: SIMD4(m.crToRed, -m.cbToGreen, -m.crToGreen, m.cbToBlue),
            develop: ViewfinderUniforms.develop(gain: gain))
        encoder.setRenderPipelineState(pipeline)
        encoder.setFragmentTexture(
            try texture(.r16Float, planes.width, planes.height, .shaderRead, planes.luma.map { Float16($0) }), index: 0)
        encoder.setFragmentTexture(
            try texture(
                .rg16Float, planes.chromaWidth, planes.chromaHeight, .shaderRead, planes.chroma.map { Float16($0) }),
            index: 1)
        encoder.setFragmentTexture(try texture(.r16Float, 1, 1, .shaderRead, [0]), index: 2)
        encoder.setFragmentBytes(&uniforms, length: MemoryLayout<ViewfinderUniforms>.stride, index: 0)
        encoder.setFragmentBytes([Float(0)], length: 4, index: 1)
        encoder.setFragmentBytes(DevelopMatch.curve, length: DevelopMatch.curve.count * 4, index: 2)
        try (look ?? ViewfinderLook(device: device)).bind(to: encoder)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()
        commands.commit()
        commands.waitUntilCompleted()
        var pixels = [SIMD4<Float>](repeating: .zero, count: width * height)
        out.getBytes(
            &pixels, bytesPerRow: width * 16, from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
        return pixels.map { SIMD3($0.x, $0.y, $0.z) }
    }

    private func texture(
        _ format: MTLPixelFormat, _ width: Int, _ height: Int, _ usage: MTLTextureUsage, _ values: [Float16]? = nil
    ) throws -> any MTLTexture {
        let d = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: format, width: width, height: height, mipmapped: false)
        d.usage = usage
        d.storageMode = .shared
        let made = try #require(device.makeTexture(descriptor: d))
        if let values {
            made.replace(
                region: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0, withBytes: values,
                bytesPerRow: values.count / height * MemoryLayout<Float16>.stride)
        }
        return made
    }
}
