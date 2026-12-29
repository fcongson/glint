import CoreGraphics
import Foundation
import Observation

/// The viewfinder aids' settings: the photo's exposure, the histogram, focus peaking, AF squares, zebras and the
/// focus magnifier, and which of them Low Power Mode and heat have switched off for now. Each change that alters the
/// preview analysis calls `analysisChanged`; `CameraController` sends the analysis to the camera, since peaking also
/// depends on focus.
@MainActor
@Observable
final class ViewfinderAidsModel {
    private(set) var isHistogramEnabled = false
    private(set) var histogramStyle = HistogramStyle.luma
    let histogramModel = HistogramModel()
    /// When focus peaking is shown: never, while focusing by hand (the default, as on a camera in MF), or always.
    private(set) var peakingShow: PeakingShow
    /// Low Power Mode or heat has peaking off for now. `peakingShow` keeps the choice, so it comes back exactly.
    private(set) var isPeakingPaused = false
    private(set) var peakingSensitivity = PeakingSensitivity.medium
    private(set) var peakingAppearance = PeakingAppearance()
    private(set) var peakingMode = PeakingMode.standard
    /// AF squares (see FocusAreas): squares on what's in focus, shown in autofocus. Off by default, since they
    /// keep the GPU viewfinder analysing every frame.
    private(set) var isFocusAreasEnabled = false
    private(set) var isZebraEnabled = false
    private(set) var zebraLevel = ZebraLevel.hundred
    /// Subject autofocus (SUBJECT AF in SET): continuous autofocus follows a person in the frame. It looks at the
    /// preview a few times a second, so it pauses with the other aids, and while a photo is developed.
    private(set) var isSubjectFocusEnabled = true
    let subjects = SubjectFocusModel()
    @ObservationIgnored private var isAnalysisPaused = false
    /// PREVIEW in SET: in PHOTO, whether the viewfinder is as bright as the photo will be (see `DevelopMatch`).
    private(set) var previewStyle: PreviewStyle
    /// Low Power Mode or heat has the camera's own preview showing for now; `previewStyle` keeps the choice.
    private(set) var isPhotoPreviewPaused = false

    // Focus magnifier (see Magnifier.swift). The point is where the viewfinder punches in: in manual focus a tap
    // moves it, in autofocus it follows the tapped focus point.
    private(set) var magnifyPoint = CGPoint(x: 0.5, y: 0.5)  // 0…1 across and down the viewfinder
    private(set) var magnification = Magnification.actual
    private(set) var isMagnifierEnabled = true  // MAG: whether touching the rail magnifies
    private(set) var isRailHeld = false  // on while the focus rail is touched, and a moment after
    @ObservationIgnored private var railReleaseTask: Task<Void, Never>?

    /// What Low Power Mode and heat switched off, so each comes back when its reason ends.
    @ObservationIgnored private var pauses = ViewfinderAidPauses()
    @ObservationIgnored var analysisChanged: @MainActor () -> Void = {}

    /// Peaking, zebras and the magnifier are drawn on the GPU; without Metal they stay off.
    let isGPUAvailable: Bool

    init(isGPUAvailable: Bool) {
        self.isGPUAvailable = isGPUAvailable
        peakingShow = isGPUAvailable ? .inMF : .off
        previewStyle = isGPUAvailable ? .photo : .camera
    }

    var isMagnifierAvailable: Bool { isGPUAvailable }
    var isMagnifying: Bool { isMagnifierAvailable && isMagnifierEnabled && isRailHeld }
    var isZebraShown: Bool { isZebraEnabled && isGPUAvailable }

    /// What the viewfinder is showing now, for SET.
    var shownPreviewStyle: PreviewStyle { isPhotoPreviewPaused ? .camera : previewStyle }

    var isPeakingOn: Bool { peakingShow != .off && !isPeakingPaused }
    func isPeakingShown(isAutofocus: Bool) -> Bool { isPeakingOn && peakingShow.isShown(isAutofocus: isAutofocus) }
    func areFocusAreasShown(isAutofocus: Bool) -> Bool { isFocusAreasEnabled && isAutofocus }

    /// What the GPU viewfinder draws, or nil when it draws nothing and the plain preview shows.
    func viewfinderSettings(isAutofocus: Bool, mode: CaptureMode) -> ViewfinderSettings? {
        let outlines = isPeakingShown(isAutofocus: isAutofocus)
        let focusAreas = areFocusAreasShown(isAutofocus: isAutofocus)
        let photoExposure = mode == .photo && shownPreviewStyle == .photo  // a recording is what the preview shows
        guard outlines || focusAreas || isMagnifying || isZebraShown || photoExposure else { return nil }
        return ViewfinderSettings(
            outlines: outlines, focusAreas: focusAreas, sensitivity: peakingSensitivity, appearance: peakingAppearance,
            mode: peakingMode,
            magnifier: isMagnifying ? Magnifier(center: magnifyPoint, magnification: magnification) : nil,
            zebras: isZebraShown ? zebraLevel : nil, showsPhotoExposure: photoExposure)
    }

    /// Writes these aids' choices into `saved`, the other way round from `restore`.
    func record(in saved: inout SavedSettings) {
        saved.isHistogramEnabled = isHistogramEnabled
        saved.histogramStyle = histogramStyle
        saved.peakingShow = peakingShow
        saved.peakingSensitivity = peakingSensitivity
        saved.peakingAppearance = peakingAppearance
        saved.peakingMode = peakingMode
        saved.isFocusAreasEnabled = isFocusAreasEnabled
        saved.isZebraEnabled = isZebraEnabled
        saved.zebraLevel = zebraLevel
        saved.isMagnifierEnabled = isMagnifierEnabled
        saved.isSubjectFocusEnabled = isSubjectFocusEnabled
        saved.previewStyle = previewStyle
    }

    /// Puts saved values in place, without calling `analysisChanged`: the caller sends the analysis once after.
    func restore(_ saved: SavedSettings) {
        isHistogramEnabled = saved.isHistogramEnabled ?? isHistogramEnabled
        histogramStyle = saved.histogramStyle ?? histogramStyle
        peakingShow = isGPUAvailable ? (saved.chosenPeakingShow ?? peakingShow) : .off
        peakingSensitivity = saved.peakingSensitivity ?? peakingSensitivity
        peakingAppearance = saved.peakingAppearance ?? peakingAppearance
        peakingMode = saved.peakingMode ?? peakingMode
        isFocusAreasEnabled = isGPUAvailable && (saved.isFocusAreasEnabled ?? isFocusAreasEnabled)
        isZebraEnabled = isGPUAvailable && (saved.isZebraEnabled ?? isZebraEnabled)
        zebraLevel = saved.zebraLevel ?? zebraLevel
        isMagnifierEnabled = saved.isMagnifierEnabled ?? isMagnifierEnabled
        isSubjectFocusEnabled = saved.isSubjectFocusEnabled ?? isSubjectFocusEnabled
        previewStyle = isGPUAvailable ? (saved.previewStyle ?? previewStyle) : .camera
    }

    // MARK: Preview

    /// SET's PREVIEW row. Choosing one while it's paused ends the pause, and the choice is the user's again.
    func setPreviewStyle(_ style: PreviewStyle) {
        guard style != shownPreviewStyle, style == .camera || isGPUAvailable else { return }
        previewStyle = style
        isPhotoPreviewPaused = false
        pauses.userChose(.photoPreview)
        analysisChanged()
    }

    // MARK: Histogram

    func setHistogramEnabled(_ on: Bool) {
        guard on != isHistogramEnabled else { return }
        isHistogramEnabled = on
        if !on { histogramModel.clear() }
        pauses.userChose(.histogram)
        analysisChanged()
    }

    /// SET's HISTOGRAM row: brightness, or red, green and blue.
    func setHistogramStyle(_ style: HistogramStyle) {
        guard style != histogramStyle else { return }
        histogramStyle = style
        analysisChanged()
    }

    /// Drops frames that were in flight when the histogram was switched off.
    func show(_ histogram: Histogram) {
        if isHistogramEnabled { histogramModel.show(histogram) }
    }

    // MARK: Peaking

    /// SET's SHOW row. Choosing one while peaking is paused ends the pause, and the choice is the user's again.
    func setPeakingShow(_ show: PeakingShow) {
        guard show != peakingShow || isPeakingPaused, show == .off || isGPUAvailable else { return }
        peakingShow = show
        isPeakingPaused = false
        pauses.userChose(.peaking)
        analysisChanged()
    }

    func setPeakingMode(_ mode: PeakingMode) {
        guard mode != peakingMode else { return }
        peakingMode = mode
        analysisChanged()
    }

    func setPeakingColor(_ color: PeakingColor) {
        guard color != peakingAppearance.color else { return }
        peakingAppearance.color = color
        analysisChanged()
    }

    func setPeakingLines(_ lines: PeakingLines) {
        guard lines != peakingAppearance.lines else { return }
        peakingAppearance.lines = lines
        analysisChanged()
    }

    func setPeakingSensitivity(_ sensitivity: PeakingSensitivity) {
        guard sensitivity != peakingSensitivity else { return }
        peakingSensitivity = sensitivity
        analysisChanged()
    }

    // MARK: AF squares

    func setFocusAreasEnabled(_ on: Bool) {
        guard on != isFocusAreasEnabled, !on || isGPUAvailable else { return }
        isFocusAreasEnabled = on
        pauses.userChose(.focusAreas)
        analysisChanged()
    }

    // MARK: Zebras

    func setZebraEnabled(_ on: Bool) {
        guard on != isZebraEnabled, !on || isGPUAvailable else { return }
        isZebraEnabled = on
        pauses.userChose(.zebras)
        analysisChanged()
    }

    func setZebraLevel(_ level: ZebraLevel) {
        guard level != zebraLevel else { return }
        zebraLevel = level
        analysisChanged()
    }

    // MARK: Subject autofocus

    func setSubjectFocusEnabled(_ on: Bool) {
        guard on != isSubjectFocusEnabled else { return }
        isSubjectFocusEnabled = on
        pauses.userChose(.subjects)
        analysisChanged()
    }

    /// Photos being developed pause the preview analysis (`AnalysisPause`), and subject autofocus with it.
    func setAnalysisPaused(_ paused: Bool) {
        guard paused != isAnalysisPaused else { return }
        isAnalysisPaused = paused
        analysisChanged()
    }

    /// What subject autofocus needs from the camera: detection runs when it's on, in continuous autofocus (a lens
    /// focused by hand has no subject to follow) and not paused; the face output stays attached through a pause,
    /// since adding or removing it reconfigures the session, and a photo taken just after is auto-exposed
    /// (`ReconfigureSettling`). Also tells the subject model, which clears itself when detection turns off.
    func subjectFocusNeed(isAutofocus: Bool) -> SubjectNeed {
        let on = isSubjectFocusEnabled && isAutofocus
        let need = SubjectNeed(detecting: on && !isAnalysisPaused, faceOutput: on)
        subjects.setActive(need.detecting)
        return need
    }

    // MARK: Magnifier

    /// The focus rail was touched or let go. Touching it punches in; letting go zooms back out a second later,
    /// so a pause between turns doesn't bounce the view in and out.
    func focusRailTouched(_ touching: Bool) {
        railReleaseTask?.cancel()
        if touching {
            guard !isRailHeld else { return }
            isRailHeld = true
            analysisChanged()
        } else {
            railReleaseTask = Task { [weak self] in
                try? await Task.sleep(for: .seconds(1))
                guard let self, !Task.isCancelled else { return }
                isRailHeld = false
                analysisChanged()
            }
        }
    }

    /// MAG: whether touching the focus rail magnifies, like a camera's MF Assist setting.
    func setMagnifierEnabled(_ on: Bool) {
        guard on != isMagnifierEnabled else { return }
        isMagnifierEnabled = on
        if !on { magnification = .actual }
        analysisChanged()
    }

    /// Moves the point the magnifier punches in on.
    func setMagnifyPoint(_ point: CGPoint) {
        magnifyPoint = CGPoint(x: min(max(point.x, 0), 1), y: min(max(point.y, 0), 1))
        analysisChanged()
    }

    /// 1:1, then 2:1, then back.
    func stepMagnification() {
        magnification = magnification.next
        analysisChanged()
    }

    // MARK: Pauses

    /// Low Power Mode turns off the histogram, peaking and zebras, the only extra work Glint does on every preview
    /// frame. Turning one back on keeps it on; whatever was turned off comes back when Low Power Mode ends.
    /// Returns what to tell the user, if anything.
    func lowPowerModeChanged(_ isOn: Bool) -> String? {
        if isOn {
            let paused = pauses.lowPowerBegan(enabled: enabled)
            switchAids(paused, on: false)
            return Self.message(
                paused, aids: "Low Power Mode: histogram, peaking and zebras off",
                preview: "Low Power Mode: showing the camera's preview",
                both: "Low Power Mode: camera's preview, aids off")
        }
        let back = pauses.lowPowerEnded()
        if back.any { switchAids(back, on: true) }
        return nil
    }

    /// Heat or load on the camera changed: the aids `SystemPressure` gives up at the new level go off, and the ones it
    /// allows again come back, unless Low Power Mode has come on meanwhile, which then keeps them off until it ends.
    /// Returns what to tell the user, if anything.
    func pressureChanged(from old: SystemPressure, to level: SystemPressure, lowPowerModeIsOn: Bool) -> String? {
        if level > old {
            let paused = pauses.pressureBegan(
                pausing: level.pausedAids.subtracting(old.pausedAids), enabled: enabled)
            switchAids(paused, on: false)
            return Self.message(
                paused, aids: "iPhone is hot: peaking and zebras off for now",
                preview: "iPhone is hot: camera's preview for now",
                both: "iPhone is hot: camera's preview, aids off for now")
        }
        let back = pauses.pressureEased(
            allowing: old.pausedAids.subtracting(level.pausedAids), lowPowerModeIsOn: lowPowerModeIsOn)
        switchAids(back, on: true)
        return Self.message(
            back, aids: "Cooler again: peaking and zebras back on", preview: "Cooler again: photo preview back on",
            both: "Cooler again: photo preview and aids back on")
    }

    /// What to say about a pause, by whether it changes the aids, the picture itself, or both.
    private static func message(_ changed: ViewfinderAids, aids: String, preview: String, both: String) -> String? {
        switch (changed.anyShown, changed.photoPreview) {
        case (true, true): both
        case (true, false): aids
        case (false, true): preview
        case (false, false): nil
        }
    }

    private var enabled: ViewfinderAids {
        ViewfinderAids(
            histogram: isHistogramEnabled, peaking: isPeakingOn, focusAreas: isFocusAreasEnabled,
            zebras: isZebraEnabled, subjects: isSubjectFocusEnabled,
            photoPreview: shownPreviewStyle == .photo)
    }

    /// Switches these aids on or off on Glint's own account (the user's switches are the `set…Enabled` methods).
    private func switchAids(_ aids: ViewfinderAids, on: Bool) {
        if aids.histogram {
            isHistogramEnabled = on
            if !on { histogramModel.clear() }
        }
        if aids.peaking { isPeakingPaused = !on }
        if aids.focusAreas { isFocusAreasEnabled = on }
        if aids.zebras { isZebraEnabled = on }
        if aids.subjects { isSubjectFocusEnabled = on }
        if aids.photoPreview { isPhotoPreviewPaused = !on }
        guard aids.any else { return }
        analysisChanged()
    }
}
