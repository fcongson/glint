import CoreVideo
import Observation

/// Separate from the controller so histogram updates redraw only the histogram, not the whole screen.
@MainActor
@Observable
final class HistogramModel {
    private(set) var bins: [Float] = []
    private(set) var channels: RGBBins?  // red, green and blue, while HISTOGRAM is RGB in SET
    private(set) var clipsHighlights = false
    private(set) var clipsShadows = false

    func show(_ histogram: Histogram) {
        bins = histogram.bins
        channels = histogram.channels
        clipsHighlights = histogram.clipsHighlights
        clipsShadows = histogram.clipsShadows
    }

    func clear() {
        bins = []
        channels = nil
    }
}

/// SET's HISTOGRAM row: brightness alone, or red, green and blue over each other, which shows one colour
/// clipping (a red flower, a blue sky) while brightness still looks safe.
enum HistogramStyle: Sendable, CaseIterable, Codable {
    case luma, rgb

    var title: String {
        switch self {
        case .luma: "Luma"
        case .rgb: "RGB"
        }
    }
}

/// The three colour histograms, scaled together so their heights compare.
struct RGBBins: Sendable, Equatable {
    let red: [Float]
    let green: [Float]
    let blue: [Float]
}

/// Histogram of one frame: luma, from the Y plane of a 420YpCbCr8 pixel buffer, and red, green and blue too when
/// asked (`channels`). A pure value.
///
/// Clipped highlights are found by their shape, not a fixed level. Measured on an iPhone 15 Pro, a blown-out
/// frame piles 70–80% of its pixels into a plateau two or three levels wide; the plateau starts around 235 of
/// 255 and drifts up to about 243 over a few seconds as the processing eases in; and a sprinkling of pixels
/// (sharpening halos) sits above it, up to 255. So a fixed "250 and over" missed clipping for seconds, and so
/// did taking the brightest level as white. Instead: the tallest level in the top range, if it's a sharp peak
/// (an evenly lit bright surface spreads over several levels) with little above it. Its level is the frame's
/// white (`whiteLevel`), which zebras use too.
struct Histogram: Sendable {
    static let binCount = 64
    static let shadowLuma = 5  // at or below: near black (measured: a covered lens reads 0)
    static let minimumWhite = 200  // a spike lower than this is a uniform subject, not clipped white
    static let spikeFraction: Float = 0.002  // at least this share of pixels within a level of the peak…
    static let spikeSharpness: Float = 4  // …at this many times the density of the five levels below it…
    static let strayFraction: Float = 0.5  // …with fewer pixels above it than this share of the peak
    static let highlightClipFraction: Float = 0.01  // warn when more than 1% of pixels are clipped white
    static let shadowClipFraction: Float = 0.05  // shadows are allowed more, since deep blacks are often intended

    let bins: [Float]  // 0...1, sqrt-scaled so small counts stay visible
    let clipsHighlights: Bool
    let clipsShadows: Bool
    let whiteLevel: Int?  // where clipped highlights sit in this frame, if any are
    let channels: RGBBins?  // nil unless asked for, or the buffer has no chroma plane

    /// Samples every `step`th pixel in each direction. Returns nil if the buffer has no readable luma plane.
    /// `rgb` also reads the chroma plane for `channels`; clipping is judged from luma either way.
    init?(lumaOf pixelBuffer: CVPixelBuffer, step: Int = 8, rgb: Bool = false, crop: CentreCrop = .whole) {
        guard CVPixelBufferGetPlaneCount(pixelBuffer) > 0 else { return nil }
        CVPixelBufferLockBaseAddress(pixelBuffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(pixelBuffer, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddressOfPlane(pixelBuffer, 0) else { return nil }

        let w = CVPixelBufferGetWidthOfPlane(pixelBuffer, 0)
        let h = CVPixelBufferGetHeightOfPlane(pixelBuffer, 0)
        let bytesPerRow = CVPixelBufferGetBytesPerRowOfPlane(pixelBuffer, 0)
        let ptr = base.assumingMemoryBound(to: UInt8.self)

        let chroma = rgb ? ChromaPlane(pixelBuffer) : nil
        let matrix = chroma == nil ? YCbCrMatrix.rec709 : YCbCrMatrix.of(pixelBuffer)
        var red = [Int](repeating: 0, count: Self.binCount), green = red, blue = red

        var levels = [Int](repeating: 0, count: 256)
        var total = 0
        let kept = crop.rect(in: CGSize(width: w, height: h))
        for y in stride(from: Int(kept.minY), to: Int(kept.maxY), by: step) {
            let row = ptr + y * bytesPerRow
            let chromaRow = chroma?.row(forLumaRow: y, of: h)
            for x in stride(from: Int(kept.minX), to: Int(kept.maxX), by: step) {
                levels[Int(row[x])] += 1
                total += 1
                if let chroma, let chromaRow {
                    let pair = chromaRow + chroma.offset(forLumaColumn: x, of: w)
                    let colour = matrix.rgb(y: row[x], cb: pair[0], cr: pair[1])
                    red[colour.red * Self.binCount / 256] += 1
                    green[colour.green * Self.binCount / 256] += 1
                    blue[colour.blue * Self.binCount / 256] += 1
                }
            }
        }
        guard total > 0 else { return nil }
        if chroma != nil {
            let peak = Float(max(red.max() ?? 1, green.max() ?? 1, blue.max() ?? 1, 1))
            let scaled = { (counts: [Int]) in counts.map { (Float($0) / peak).squareRoot() } }
            channels = RGBBins(red: scaled(red), green: scaled(green), blue: scaled(blue))
        } else {
            channels = nil
        }
        var counts = [Int](repeating: 0, count: Self.binCount)
        for (v, n) in levels.enumerated() { counts[v * Self.binCount / 256] += n }
        let peak = Float(max(counts.max() ?? 1, 1))
        bins = counts.map { (Float($0) / peak).squareRoot() }
        clipsShadows = Float(levels[0...Self.shadowLuma].reduce(0, +)) / Float(total) > Self.shadowClipFraction

        let white = Self.clippedWhite(levels, total: total)
        whiteLevel = white
        let hi = white.map { levels[($0 - 1)...].reduce(0, +) } ?? 0
        clipsHighlights = Float(hi) / Float(total) > Self.highlightClipFraction
    }

    /// The level of the clipping plateau near the top of `levels`, if there is one.
    static func clippedWhite(_ levels: [Int], total: Int) -> Int? {
        // The tallest level in the top range (the highest, if tied).
        var peak = minimumWhite
        for v in minimumWhite...255 where levels[v] >= levels[peak] { peak = v }
        guard levels[peak] > 0 else { return nil }
        let spike = Float(levels[(peak - 1)...min(peak + 1, 255)].reduce(0, +))
        let below = Float(levels[(peak - 7)...(peak - 3)].reduce(0, +))
        let above = peak + 2 <= 255 ? Float(levels[(peak + 2)...].reduce(0, +)) : 0
        guard spike >= Float(total) * spikeFraction,
            spike / 3 >= spikeSharpness * below / 5,
            above <= strayFraction * spike
        else { return nil }
        return peak
    }
}

/// The chroma plane of a locked 420YpCbCr8 buffer: Cb and Cr interleaved, usually at half the luma's size each way.
private struct ChromaPlane {
    let base: UnsafePointer<UInt8>
    let bytesPerRow: Int
    let width: Int
    let height: Int

    init?(_ pixelBuffer: CVPixelBuffer) {
        guard CVPixelBufferGetPlaneCount(pixelBuffer) > 1,
            let plane = CVPixelBufferGetBaseAddressOfPlane(pixelBuffer, 1)
        else { return nil }
        base = UnsafePointer(plane.assumingMemoryBound(to: UInt8.self))
        bytesPerRow = CVPixelBufferGetBytesPerRowOfPlane(pixelBuffer, 1)
        width = CVPixelBufferGetWidthOfPlane(pixelBuffer, 1)
        height = CVPixelBufferGetHeightOfPlane(pixelBuffer, 1)
    }

    func row(forLumaRow y: Int, of lumaHeight: Int) -> UnsafePointer<UInt8> {
        base + min(y * height / lumaHeight, height - 1) * bytesPerRow
    }

    /// Where the Cb of luma column `x` is within a row; its Cr follows.
    func offset(forLumaColumn x: Int, of lumaWidth: Int) -> Int {
        min(x * width / lumaWidth, width - 1) * 2
    }
}
