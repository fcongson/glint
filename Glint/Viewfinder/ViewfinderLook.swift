import CoreImage
import Foundation
import Metal
import os

/// The look the viewfinder draws with. A look's table is applied to photos by Core Image, which also takes care of its
/// colour space, input range and log conversion. Here the same code runs once over a cube of evenly spaced Display P3
/// colours, and the shader looks each pixel up in the result, so the viewfinder and the photo can't disagree about what
/// a look does.
///
/// `set` is called from the main thread, `bind` on the analysis queue, and the cube is made on a queue of its own, so
/// what they share is behind a lock.
final class ViewfinderLook: @unchecked Sendable {
    /// Points along each side of the cube: the same as a converted log look has, so those are read at their own points.
    static let size = LookBaker.size

    private struct State {
        var wanted: Look?
        var cube: (any MTLTexture)?
    }

    private let tables: LookTables
    private let device: any MTLDevice
    private let placeholder: any MTLTexture  // the shader needs something bound even with no look
    private let queue = DispatchQueue(label: "glint.viewfinder-look", qos: .userInitiated)
    private let lock = NSLock()
    private var state = State()  // behind `lock`

    init(device: any MTLDevice, tables: LookTables = .shared) throws {
        guard let placeholder = Self.texture(size: 1, on: device) else {
            throw ViewfinderRenderer.SetupError.unavailable
        }
        self.device = device
        self.tables = tables
        self.placeholder = placeholder
    }

    /// Whether frames are being drawn with a look.
    var isShown: Bool { lock.withLock { state.cube != nil } }

    /// Draws with `look` from now on; nil or Neutral is the plain develop. Making the cube takes a moment, in which the
    /// look before it stays.
    func set(_ look: Look?) {
        let look = look == .neutral ? nil : look
        let changed = lock.withLock {
            guard look != state.wanted else { return false }
            state.wanted = look
            if look == nil { state.cube = nil }
            return true
        }
        guard changed, let look else { return }
        queue.async { [self] in
            guard lock.withLock({ state.wanted == look }) else { return }  // another was chosen while this one waited
            let cube = Self.values(of: look, in: tables).flatMap(cube)
            lock.withLock {
                if state.wanted == look { state.cube = cube }
            }
        }
    }

    /// Hands the look to the shader, as `look` and `lookSize` in Viewfinder.metal.
    func bind(to encoder: any MTLRenderCommandEncoder) {
        let cube = lock.withLock { state.cube }
        var size = Float(cube?.width ?? 0)
        encoder.setFragmentTexture(cube ?? placeholder, index: 3)
        encoder.setFragmentBytes(&size, length: MemoryLayout<Float>.size, index: 3)
    }

    private static let context = CIContext(options: [.cacheIntermediates: false])

    /// The cube's points as a picture `size` wide, red changing fastest, with each blue level's rows after the last
    /// one's.
    private static let points: Data = {
        var points = [Float](repeating: 1, count: size * size * size * 4)
        for index in 0..<(size * size * size) {
            points[index * 4] = Float(index % size) / Float(size - 1)
            points[index * 4 + 1] = Float(index / size % size) / Float(size - 1)
            points[index * 4 + 2] = Float(index / (size * size)) / Float(size - 1)
        }
        return points.withUnsafeBytes { Data($0) }
    }()

    /// What `look` makes of each point of the cube, as Display P3 RGBA in the same order. Nil if the look has no table
    /// that can be read, when a photo is left plain too.
    static func values(of look: Look, in tables: LookTables) -> [Float16]? {
        guard let prepared = tables.prepared(for: look), let p3 = CGColorSpace(name: CGColorSpace.displayP3) else {
            return nil
        }
        let extent = CGSize(width: size, height: size * size)
        let picture = CIImage(
            bitmapData: points, bytesPerRow: size * 4 * MemoryLayout<Float>.stride, size: extent, format: .RGBAf,
            colorSpace: p3)
        var result = [Float16](repeating: 0, count: size * size * size * 4)
        context.render(
            picture.applying(prepared.table, in: prepared.space), toBitmap: &result, rowBytes: rowBytes,
            bounds: CGRect(origin: .zero, size: extent), format: .RGBAh, colorSpace: p3)
        return result
    }

    private static let rowBytes = size * 4 * MemoryLayout<Float16>.stride

    private func cube(_ values: [Float16]) -> (any MTLTexture)? {
        guard let texture = Self.texture(size: Self.size, on: device) else { return nil }
        texture.replace(
            region: MTLRegionMake3D(0, 0, 0, Self.size, Self.size, Self.size), mipmapLevel: 0, slice: 0,
            withBytes: values, bytesPerRow: Self.rowBytes, bytesPerImage: Self.rowBytes * Self.size)
        return texture
    }

    private static func texture(size: Int, on device: any MTLDevice) -> (any MTLTexture)? {
        let descriptor = MTLTextureDescriptor()
        descriptor.textureType = .type3D
        descriptor.pixelFormat = .rgba16Float  // full floats can't be blended between points on every iPhone
        descriptor.width = size
        descriptor.height = size
        descriptor.depth = size
        descriptor.usage = .shaderRead
        return device.makeTexture(descriptor: descriptor)
    }
}
