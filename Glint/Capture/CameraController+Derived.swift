import Foundation

/// What the camera screen's state works out to, for views and SET. Read-only, so it needs nothing private.
extension CameraController {
    /// What the GPU viewfinder draws; nil when the camera's own preview shows.
    var viewfinderSettings: ViewfinderSettings? { aids.viewfinderSettings(isAutofocus: isAutofocus, mode: captureMode) }
    var isViewfinderDrawn: Bool { viewfinderSettings != nil }

    /// The shutter actually in use: in video, A means the 180° rule and nothing is slower than a frame.
    var effectiveShutterDenominator: Double {
        guard captureMode == .video else { return shutterDenominator }
        return videoFormat.exposure(auto: manual ? auto : AutoSettings(), shutterDenominator: shutterDenominator)
            .shutterDenominator
    }

    /// The shutter speeds the ruler offers: what this camera can reach, and in VIDEO nothing slower than a frame.
    var shutterStops: [Double] { limits.shutterStops(frameRate: captureMode == .video ? videoFormat.frameRate : nil) }

    /// The crop that will really be applied. A RAW photo is a DNG, which always keeps the full sensor, so while FILE
    /// is RAW the chosen aspect is kept for later but does nothing (HEIC and RAW+HEIC crop the HEIC).
    var appliedAspect: AspectRatio { fileType == .raw ? .fourThree : aspect }

    /// Whether ASPECT can be changed, for SET to grey it out otherwise.
    var stillFormat: StillFormat { StillFormat(fileType: fileType, aspect: appliedAspect, look: looks.selected) }
    var canChooseAspect: Bool { fileType != .raw }
    /// RAW saves the DNG as shot, so there's no HEIC to give a look.
    var canChooseLook: Bool { fileType != .raw }
    /// The look the next photo will get, for the top bar; nil where none applies (RAW, VIDEO).
    var shownLook: Look? { captureMode == .photo && canChooseLook ? looks.selected : nil }
}
