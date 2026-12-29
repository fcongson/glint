/// The per-frame viewfinder aids: the only extra work Glint does on every preview frame.
enum ViewfinderAid: Sendable { case histogram, peaking, focusAreas, zebras, subjects, photoPreview }

/// A set of the aids: which are on, which to switch off, which to bring back.
struct ViewfinderAids: Equatable, Sendable {
    var histogram = false
    var peaking = false
    var focusAreas = false  // AF squares: the same analysis as peaking, so they pause with it
    var zebras = false
    var subjects = false  // subject autofocus looks for people a few times a second
    var photoPreview = false  // the viewfinder showing the photo's exposure, drawn by Glint on every frame

    var any: Bool { histogram || peaking || focusAreas || zebras || subjects || photoPreview }
    /// Whether any is one the user sees on the viewfinder, which is what they're told about when it's paused.
    var anyShown: Bool { histogram || peaking || focusAreas || zebras }
}

/// Remembers which aids Glint switched off by itself, and why, so each comes back when its reason ends.
///
/// Low Power Mode turns off the histogram, peaking, AF squares, zebras, subject autofocus and the photo
/// preview; heat or load (system
/// pressure at serious and up) turns off all of those but the histogram,
/// which is cheap. An aid the user
/// switches themselves is theirs from then on: it's forgotten here and stays how they left it. If pressure eases while Low Power Mode is
/// still on, what pressure paused is handed to Low Power Mode, to come back when that ends.
///
/// Only the bookkeeping: each call returns the aids to switch, and `ViewfinderAidsModel` switches them.
struct ViewfinderAidPauses: Equatable, Sendable {
    private(set) var forLowPower = ViewfinderAids()
    private(set) var forPressure = ViewfinderAids()

    /// Low Power Mode came on. Returns the aids to switch off: all that are on.
    mutating func lowPowerBegan(enabled: ViewfinderAids) -> ViewfinderAids {
        guard enabled.any else { return ViewfinderAids() }
        forLowPower = enabled
        return enabled
    }

    /// Low Power Mode ended. Returns the aids to switch back on.
    mutating func lowPowerEnded() -> ViewfinderAids {
        defer { forLowPower = ViewfinderAids() }
        return forLowPower
    }

    /// Pressure reached the level that pauses aids. Returns the aids to switch off: peaking, AF squares and zebras, if on.
    mutating func pressureBegan(enabled: ViewfinderAids) -> ViewfinderAids {
        let heavy = ViewfinderAids(
            peaking: enabled.peaking, focusAreas: enabled.focusAreas, zebras: enabled.zebras,
            subjects: enabled.subjects, photoPreview: enabled.photoPreview)
        guard heavy.any else { return ViewfinderAids() }
        forPressure = heavy
        return heavy
    }

    /// Pressure eased. Returns the aids to switch back on: none while Low Power Mode is on, which takes them over.
    mutating func pressureEased(lowPowerModeIsOn: Bool) -> ViewfinderAids {
        let paused = forPressure
        forPressure = ViewfinderAids()
        guard lowPowerModeIsOn else { return paused }
        forLowPower.peaking = forLowPower.peaking || paused.peaking
        forLowPower.focusAreas = forLowPower.focusAreas || paused.focusAreas
        forLowPower.zebras = forLowPower.zebras || paused.zebras
        forLowPower.subjects = forLowPower.subjects || paused.subjects
        forLowPower.photoPreview = forLowPower.photoPreview || paused.photoPreview
        return ViewfinderAids()
    }

    /// The user switched this aid on or off themselves, so it's no longer Glint's to bring back.
    mutating func userChose(_ aid: ViewfinderAid) {
        switch aid {
        case .histogram:
            forLowPower.histogram = false
        case .peaking:
            forLowPower.peaking = false
            forPressure.peaking = false
        case .focusAreas:
            forLowPower.focusAreas = false
            forPressure.focusAreas = false
        case .zebras:
            forLowPower.zebras = false
            forPressure.zebras = false
        case .subjects:
            forLowPower.subjects = false
            forPressure.subjects = false
        case .photoPreview:
            forLowPower.photoPreview = false
            forPressure.photoPreview = false
        }
    }
}
