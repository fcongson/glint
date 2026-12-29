import AVFoundation
import os

/// Receives preview frames from `output` on its own queue for whichever of the histogram and the GPU viewfinder
/// (focus peaking, the magnifier) is wanted: the histogram about five times a second, and every frame to
/// `renderer`, which draws the viewfinder. `output` stays attached to the session, with its connection enabled only
/// while one is wanted, so frames only arrive then.
///
/// Owned by `CaptureSession`; only `setSubjectAngle` (the orientation sensor's queue) and `setMeter` (wherever the
/// device reports a change), each behind its own lock, are called from elsewhere. `wants` is set from the session's
/// actor and read on `queue`, so it sits behind a lock; `lastHistogram` is only touched by the delegate callback,
/// which AVFoundation always calls on `queue`.
final class FrameAnalyzer: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, @unchecked Sendable {
    struct Wants: Sendable, Equatable {
        var histogram = false
        var histogramRGB = false  // the histogram also wants red, green and blue (HISTOGRAM in SET)
        var viewfinder: ViewfinderSettings?  // non-nil while the GPU viewfinder draws
        var subjects = false  // subject autofocus looks for people a few times a second
        var motion = false  // Auto's minimum shutter follows movement in the scene (`MotionAnalyzer`)
        var any: Bool { histogram || viewfinder != nil || subjects || motion }
    }

    let output = AVCaptureVideoDataOutput()
    private let queue = DispatchQueue(label: "glint.analysis")
    private let wants = OSAllocatedUnfairLock(initialState: Wants())
    private var lastHistogram: Double = 0
    private var lastSubjects: Double = 0
    private let publishHistogram: @Sendable (Histogram) -> Void
    private let publishBodies: @Sendable ([SubjectCandidate]) -> Void
    private let subjectDetector = SubjectDetector()
    private let subjectAngle = OSAllocatedUnfairLock(initialState: 90)
    let motion: MotionAnalyzer
    private var lastMotion: Double = 0
    private let renderer: ViewfinderRenderer?

    /// The level clipped white was last seen at (see `Histogram.whiteLevel`), remembered per lens and format
    /// (`setWhiteKey`) so zebras are right from the first frame. With nothing remembered yet, full scale, so zebras
    /// at 100% don't mark bright areas that aren't clipped. Only touched on `queue`.
    private var whiteLevel = 255
    private var whiteKey: String?  // only touched on `queue`
    private let nextWhiteKey = OSAllocatedUnfairLock<String?>(initialState: nil)
    private let whiteLevels = WhiteLevelStore()

    /// Which lens and format frames now come from; the next frame picks up the white level learned for it.
    func setWhiteKey(_ key: String) {
        nextWhiteKey.withLock { $0 = key }
    }

    /// On `queue`: switch to the white level remembered for the current lens and format, if that changed.
    private func followWhiteKey() {
        guard let key = nextWhiteKey.withLock({ $0 }), key != whiteKey else { return }
        whiteKey = key
        whiteLevel = whiteLevels.level(for: key) ?? 255
    }

    private func learnWhite(_ white: Int) {
        guard white != whiteLevel else { return }
        whiteLevel = white
        if let whiteKey { whiteLevels.save(white, for: whiteKey) }
    }

    private let meter = OSAllocatedUnfairLock(initialState: DevelopMatch.Meter())

    /// The light meter's latest reading, which the photo's exposure is worked out from.
    func setMeter(_ new: DevelopMatch.Meter) {
        meter.withLock { $0 = new }
    }

    private let crop = OSAllocatedUnfairLock(initialState: CentreCrop.whole)

    /// What the lens keeps of each frame, so the histogram counts only what will be in the photo.
    func setCrop(_ new: CentreCrop) {
        crop.withLock { $0 = new }
    }

    init(
        histogram: @escaping @Sendable (Histogram) -> Void, bodies: @escaping @Sendable ([SubjectCandidate]) -> Void,
        motion: @escaping @Sendable (Double) -> Void, renderer: ViewfinderRenderer?
    ) {
        publishHistogram = histogram
        publishBodies = bodies
        self.motion = MotionAnalyzer(report: motion)
        self.renderer = renderer
        super.init()
        output.alwaysDiscardsLateVideoFrames = true
        // Frame size is chosen in `set(_:)`: full size only while magnifying or showing AF squares.
        output.automaticallyConfiguresOutputBufferDimensions = false
        output.deliversPreviewSizedOutputBuffers = true
        output.videoSettings = [  // luma for everything; the chroma plane only for the RGB histogram
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarFullRange
        ]
        output.setSampleBufferDelegate(self, queue: queue)
    }

    /// How the phone is held, as the camera's clockwise rotation from upright (`videoRotationAngle`), so people are
    /// looked for the right way up.
    func setSubjectAngle(_ angle: Int) {
        subjectAngle.withLock { $0 = angle }
    }

    /// Turns the motion analysis on or off, leaving what else wants frames alone. Returns whether the output's
    /// frames should now flow.
    func setMotion(_ on: Bool) -> Bool {
        let wanted = wants.withLock { current in
            current.motion = on
            return current.any
        }
        motion.setRunning(on)
        return wanted
    }

    /// Whether anything wants frames right now.
    var isWanted: Bool { wants.withLock { $0.any } }

    var isMotionOn: Bool { wants.withLock { $0.motion } }

    /// Screen-sized frames unless the GPU viewfinder needs full resolution (AF squares, magnifying).
    private static func previewSized(_ wants: Wants) -> Bool {
        wants.viewfinder?.needsFullResolution != true
    }

    /// Whether `new` changes the output's frame size, which has to happen inside a session configuration.
    func needsReconfiguration(for new: Wants) -> Bool {
        output.deliversPreviewSizedOutputBuffers != Self.previewSized(new)
    }

    /// The histogram and peaking take roughly screen-sized frames, which cost much less memory traffic. Magnifying takes
    /// full-size ones and shrinks them itself by a whole factor (block averaging) on the GPU, so its filter sees a
    /// known, clean scale rather than whatever the preview scaler did. If that changes the frame size
    /// (`needsReconfiguration`), the caller wraps this in a session configuration.
    func set(_ asked: Wants) {
        let (hadViewfinder, new) = wants.withLock { current -> (Bool, Wants) in
            var merged = asked
            merged.motion = current.motion  // not the aids' to say; see `setMotion`
            defer { current = merged }
            return (current.viewfinder != nil, merged)
        }
        if hadViewfinder, new.viewfinder == nil { releaseViewfinderResources() }
        let previewSized = Self.previewSized(new)
        if output.deliversPreviewSizedOutputBuffers != previewSized {
            output.deliversPreviewSizedOutputBuffers = previewSized
        }
    }

    /// The GPU viewfinder has stopped drawing (peaking, magnifying and zebras all off, or the camera stopped), so
    /// its scratch textures can go. On `queue`, after any frame being drawn now.
    func releaseViewfinderResources() {
        guard let renderer else { return }
        queue.async { renderer.releaseWorkspace() }
    }

    func captureOutput(
        _ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection
    ) {
        let current = wants.withLock { $0 }
        let t = CMTimeGetSeconds(CMSampleBufferGetPresentationTimeStamp(sampleBuffer))
        // The histogram also finds the frame's white level, which zebras need even with HIST off.
        let doHistogram = (current.histogram || current.viewfinder?.zebras != nil) && t - lastHistogram > 0.2
        let doViewfinder = current.viewfinder != nil && renderer != nil
        let doSubjects = current.subjects && t - lastSubjects >= SubjectDetector.interval
        let doMotion = current.motion && t - lastMotion >= MotionAnalyzer.interval
        guard doHistogram || doViewfinder || doSubjects || doMotion,
            let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer)
        else { return }
        followWhiteKey()
        if doHistogram,
            let histogram = Histogram(
                lumaOf: pixelBuffer, rgb: current.histogram && current.histogramRGB, crop: crop.withLock { $0 })
        {
            lastHistogram = t
            if let white = histogram.whiteLevel { learnWhite(white) }
            if current.histogram { publishHistogram(histogram) }
        }
        if doSubjects {
            lastSubjects = t
            publishBodies(subjectDetector.bodies(in: pixelBuffer, angle: subjectAngle.withLock { $0 }))
        }
        if doMotion {
            lastMotion = t
            motion.process(pixelBuffer, at: t)
        }
        if doViewfinder, var settings = current.viewfinder {
            settings.zebraWhite = whiteLevel
            settings.crop = crop.withLock { $0 }
            if settings.showsPhotoExposure {
                settings.developGain = DevelopMatch.gain(for: pixelBuffer, meter: meter.withLock { $0 })
            }
            renderer?.render(pixelBuffer, settings: settings)
        }
    }
}
