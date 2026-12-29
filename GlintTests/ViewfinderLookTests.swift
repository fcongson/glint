import CoreGraphics
import CoreImage
import Foundation
import Metal
import Testing
import simd

@testable import Glint

/// The look in the viewfinder: the same as the photo gets, and following what's chosen.
@Suite("Viewfinder look")
struct ViewfinderLookTests {
    private func store() -> LookStore {
        LookStore(
            directory: FileManager.default.temporaryDirectory.appendingPathComponent("tables-\(UUID().uuidString)"))
    }

    /// What a photo's develop pipeline makes of a Display P3 colour.
    private func photo(_ colour: SIMD3<Float>, _ look: Look, _ tables: LookTables) throws -> SIMD3<Float> {
        let p3 = try #require(CGColorSpace(name: CGColorSpace.displayP3))
        let input = CIImage(
            bitmapData: [colour.x, colour.y, colour.z, 1].withUnsafeBytes { Data($0) }, bytesPerRow: 16,
            size: CGSize(width: 1, height: 1), format: .RGBAf, colorSpace: p3)
        var pixel = SIMD4<Float>.zero
        CIContext().render(
            ReviewImageRenderer.applying(look, to: input, tables: tables), toBitmap: &pixel, rowBytes: 16,
            bounds: CGRect(x: 0, y: 0, width: 1, height: 1), format: .RGBAf, colorSpace: p3)
        return SIMD3(pixel.x, pixel.y, pixel.z)
    }

    /// Colours as the camera sends them, light and dark, grey and strongly coloured.
    private static let frames: [SIMD3<Float>] = [  // luma, Cb, Cr
        [0.5, 0.5, 0.5], [0.13, 0.5, 0.5], [0.9, 0.5, 0.5], [0.55, 0.42, 0.6], [0.35, 0.45, 0.42], [0.6, 0.62, 0.42],
        [0.3, 0.45, 0.7], [0.7, 0.3, 0.55],
    ]

    /// Drawn with the look, each colour is what the photo's pipeline makes of the same colour drawn plain.
    private func expectMatch(_ look: Look, tables: LookTables, within tolerance: Float) async throws {
        let shader = try ViewfinderShader()
        let shown = try await shader.loaded(look, tables: tables)
        for frame in Self.frames {
            let plain = try shader.pixel(luma: frame.x, cb: frame.y, cr: frame.z, gain: 1)
            let drawn = try shader.pixel(luma: frame.x, cb: frame.y, cr: frame.z, gain: 1, look: shown)
            let expected = try photo(plain, look, tables)
            let off = abs(drawn - expected).max()
            #expect(off < tolerance, "\(look.name) \(frame): \(drawn), the photo \(expected)")
        }
    }

    @Test(arguments: Look.builtIn.filter { $0 != .neutral })
    func aBuiltInLookIsDrawnAsThePhotoGetsIt(look: Look) async throws {
        try await expectMatch(look, tables: .shared, within: 0.012)
    }

    /// An imported table in each colour space there is, log included.
    @Test(arguments: InputSpace.allCases)
    func anImportedLookIsDrawnAsThePhotoGetsIt(space: InputSpace) async throws {
        let store = store()
        let look = Look.imported(id: UUID().uuidString, name: "Mine", inputSpace: space)
        try store.write(try #require(LookTables.shared.table(for: .muted)), id: look.id)
        try await expectMatch(look, tables: LookTables(bundle: .main, store: store), within: 0.012)
    }

    @Test func theLookIsLeftOffTheCamerasOwnPreview() async throws {
        let shader = try ViewfinderShader()
        let mono = try await shader.loaded(.mono)
        let plain = try shader.pixel(luma: 0.4, cb: 0.4, cr: 0.6, gain: nil)
        #expect(try shader.pixel(luma: 0.4, cb: 0.4, cr: 0.6, gain: nil, look: mono) == plain)
        let looked = try shader.pixel(luma: 0.4, cb: 0.4, cr: 0.6, gain: 1, look: mono)
        #expect(looked.max() - looked.min() < 0.01, "mono is grey")
    }

    @Test func neutralAndNoLookAreThePlainDevelop() async throws {
        let shader = try ViewfinderShader()
        for look in [nil, Look.neutral] {
            let shown = try await shader.loaded(.standard)
            shown.set(look)
            #expect(!shown.isShown)
        }
    }

    @Test func theLastOfSeveralQuickChoicesIsTheOneDrawn() async throws {
        let shader = try ViewfinderShader()
        let shown = try await shader.loaded(.standard)
        for look in [Look.muted, .standard, .muted, .mono] { shown.set(look) }
        let mono = try shader.pixel(luma: 0.4, cb: 0.4, cr: 0.6, gain: 1, look: try await shader.loaded(.mono))
        var drawn = SIMD3<Float>.zero
        for _ in 0..<2000 where drawn != mono {
            try await Task.sleep(for: .milliseconds(10))
            drawn = try shader.pixel(luma: 0.4, cb: 0.4, cr: 0.6, gain: 1, look: shown)
        }
        #expect(drawn == mono)
    }

    /// Its photo is saved plain, so the viewfinder is too.
    @Test func aLookWhoseTableIsGoneHasNothingToDraw() {
        let gone = Look.imported(id: UUID().uuidString, name: "Gone", inputSpace: .srgb)
        #expect(ViewfinderLook.values(of: gone, in: LookTables(bundle: .main, store: store())) == nil)
    }
}
