import AVFoundation

/// How hard heat and load are pushing the camera, from `AVCaptureDevice.systemPressureState`, and what Glint gives up
/// at each level. Apple's advice (WWDC26 "Build a responsive camera app that launches quickly"): as pressure rises,
/// throttle GPU work, minimise UI work and lower the frame rate, so the camera keeps running instead of the system
/// shutting it down. Peaking is the heavy GPU work here, so it goes first.
enum SystemPressure: Int, Comparable, Sendable {
    case nominal, fair, serious, critical, shutdown

    init(_ level: AVCaptureDevice.SystemPressureState.Level) {
        if level == .fair {
            self = .fair
        } else if level == .serious {
            self = .serious
        } else if level == .critical {
            self = .critical
        } else if level == .shutdown {
            self = .shutdown
        } else {
            self = .nominal
        }
    }

    static func < (a: SystemPressure, b: SystemPressure) -> Bool { a.rawValue < b.rawValue }

    /// Fair and up: peaking analyses every other frame (drawing the others with the last outlines).
    var peakingInterval: Int { self >= .fair ? 2 : 1 }

    /// Serious and up: peaking, zebras and the analysis of movement and people go off. The histogram stays: it's a
    /// small CPU job on preview-sized frames, a few times a second.
    var pausesViewfinderAids: Bool { self >= .serious }

    /// Critical and up: the photo preview goes too, and with it the look. It stays until then because without it the
    /// viewfinder no longer shows what the photo will look like, and drawing a preview-sized frame is much less work
    /// than analysing one.
    var pausesPhotoPreview: Bool { self >= .critical }

    /// The viewfinder aids that are off at this level.
    var pausedAids: ViewfinderAids {
        let heavy = pausesViewfinderAids
        return ViewfinderAids(
            peaking: heavy, focusAreas: heavy, zebras: heavy, subjects: heavy, photoPreview: pausesPhotoPreview)
    }

    /// Critical and up: the preview drops to `PreviewFrameRate.reduced` in PHOTO. Never in VIDEO, where the frame
    /// rate is the recording's.
    var reducesFrameRate: Bool { self >= .critical }
}
