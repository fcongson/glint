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

extension ViewfinderAids {
    /// Combines two sets, aid by aid.
    private func combined(_ other: ViewfinderAids, _ rule: (Bool, Bool) -> Bool) -> ViewfinderAids {
        ViewfinderAids(
            histogram: rule(histogram, other.histogram), peaking: rule(peaking, other.peaking),
            focusAreas: rule(focusAreas, other.focusAreas), zebras: rule(zebras, other.zebras),
            subjects: rule(subjects, other.subjects), photoPreview: rule(photoPreview, other.photoPreview))
    }

    func union(_ other: ViewfinderAids) -> ViewfinderAids { combined(other) { $0 || $1 } }
    func intersection(_ other: ViewfinderAids) -> ViewfinderAids { combined(other) { $0 && $1 } }
    func subtracting(_ other: ViewfinderAids) -> ViewfinderAids { combined(other) { $0 && !$1 } }
}

/// Remembers which aids Glint switched off by itself, and why, so each comes back when its reason ends.
///
/// Low Power Mode turns off all of them; heat or load turns off more as it rises (`SystemPressure.pausedAids`). An aid
/// the user switches themselves is theirs from then on: it's forgotten here and stays how they left it. If pressure
/// eases while Low Power Mode is still on, what pressure paused is handed to Low Power Mode, to come back when that
/// ends.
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

    /// Pressure rose to a level that pauses `aids`. Returns those of them to switch off: the ones that are on.
    mutating func pressureBegan(pausing aids: ViewfinderAids, enabled: ViewfinderAids) -> ViewfinderAids {
        let paused = enabled.intersection(aids)
        forPressure = forPressure.union(paused)
        return paused
    }

    /// Pressure eased to a level that allows `aids` again. Returns the ones to switch back on: none while Low Power
    /// Mode is on, which takes them over.
    mutating func pressureEased(allowing aids: ViewfinderAids, lowPowerModeIsOn: Bool) -> ViewfinderAids {
        let back = forPressure.intersection(aids)
        forPressure = forPressure.subtracting(aids)
        guard lowPowerModeIsOn else { return back }
        forLowPower = forLowPower.union(back)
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
