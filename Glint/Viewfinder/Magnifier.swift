import CoreGraphics
import simd

// Focus magnifier, as on a camera: the viewfinder punches in on the focus point so you can judge focus by eye.
// It comes on while you touch the focus rail and goes off a second after you let go (Sony's "MF Assist"), or
// stays on with the MAG switch. It's drawn by the GPU viewfinder (ViewfinderRenderer) from the full-resolution
// frame, so it shows the photo's real detail, not an enlarged preview.

/// How far the magnifier punches in. 1:1 puts one pixel of the frame on one pixel of the screen: the most
/// detail there is. 2:1 goes further, for when the screen is too small to judge 1:1.
enum Magnification: Int, CaseIterable, Sendable {
    case actual, double

    var factor: Float {
        switch self {
        case .actual: 1
        case .double: 2
        }
    }

    /// Screen pixels per pixel of the picture. A lens's crop has fewer pixels, so it's punched in that much further,
    /// to show the subject as large as on the whole frame.
    private func ratio(_ crop: CentreCrop) -> Int { Int(Double(factor) * crop.factor) }

    func title(_ crop: CentreCrop) -> String { "\(ratio(crop)):1" }

    /// For VoiceOver, which reads "1:1" as a ratio.
    func spoken(_ crop: CentreCrop) -> String {
        switch ratio(crop) {
        case 1: "actual pixels"
        case 2: "double"
        default: "\(ratio(crop)) times"
        }
    }

    var next: Magnification { self == .actual ? .double : .actual }
}

/// What to magnify: a point in the viewfinder (0…1 across and down the viewfinder, as you see it) and how far.
struct Magnifier: Equatable, Sendable {
    var center: CGPoint
    var magnification: Magnification

    /// How much bigger than the fitted picture the view is drawn: 1:1 is however many frame pixels fit across one
    /// screen pixel of the fitted picture.
    static func zoom(
        for magnification: Magnification, uprightFrameWidth: Int, pictureWidthOnScreen: Float, crop: CentreCrop = .whole
    ) -> Float {
        guard pictureWidthOnScreen > 0 else { return 1 }
        return max(1, Float(uprightFrameWidth) / pictureWidthOnScreen) * magnification.factor * Float(crop.factor)
    }

    /// The centre of the magnified region in picture coordinates (0…1 of the fitted picture), kept far enough
    /// from the edges that the region stays inside the picture. `scale` is the fitted picture's size as a
    /// fraction of the view.
    static func pictureCenter(viewCenter: CGPoint, scale: SIMD2<Float>, zoom: Float) -> SIMD2<Float> {
        let view = SIMD2(Float(viewCenter.x), Float(viewCenter.y))
        let picture = (view - 0.5) / scale + 0.5
        let half = 0.5 / max(zoom, 1)
        return simd_clamp(picture, SIMD2(repeating: half), SIMD2(repeating: 1 - half))
    }
}

/// Everything the GPU viewfinder needs to draw a frame: outlines (focus peaking) or not, AF squares or not,
/// magnified or not, zebras or not, and with the photo's exposure or not.
struct ViewfinderSettings: Equatable, Sendable {
    var outlines = false
    var focusAreas = false  // AF squares (see FocusAreas), judged at `sensitivity`
    var sensitivity = PeakingSensitivity.medium
    var appearance = PeakingAppearance()
    var mode = PeakingMode.standard
    var magnifier: Magnifier?
    var zebras: ZebraLevel?
    var zebraWhite = 255  // where clipped white sits in the frames (from the histogram), for zebra levels
    var crop = CentreCrop.whole  // what the lens keeps of each frame
    var showsPhotoExposure = false  // as bright as the photo will be (see DevelopMatch)
    var developGain: Float?  // this frame's, worked out from the meter as it arrives

    /// AF squares and magnifying need full-resolution frames. Zebras and peaking are happy with screen-sized ones,
    /// which cost much less battery: on an iPhone 12 Pro Max peaking added 1.1% an hour with them and 3.8% with
    /// full-size ones, and its outlines looked no less accurate.
    var needsFullResolution: Bool { focusAreas || magnifier != nil }
}
