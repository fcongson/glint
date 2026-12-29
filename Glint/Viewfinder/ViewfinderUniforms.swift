import simd

/// What the shader that draws a frame is told about it. Matches `ViewfinderUniforms` in Viewfinder.metal, which says
/// what each is.
struct ViewfinderUniforms {
    var scale: SIMD2<Float>
    var matrix: SIMD4<Float>
    var color = SIMD4<Float>.zero
    var lines = SIMD4<Float>.zero
    var magnify = SIMD4<Float>(0.5, 0.5, 1, 0)
    var zebra = SIMD4<Float>.zero
    var areas = SIMD4<Float>.zero
    var areaColor = SIMD4<Float>.zero
    var develop = SIMD4<Float>.zero

    /// `develop` for a frame scaled by `gain`, or nil to draw it as the camera delivered it.
    static func develop(gain: Float?) -> SIMD4<Float> { SIMD4(DevelopMatch.luminanceWeights, gain ?? 0) }
}
