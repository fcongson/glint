import CoreGraphics
import Testing

@testable import Glint

/// Which viewfinder aids are on, what the GPU viewfinder is asked to draw, and what Low Power Mode and heat switch
/// off and bring back.
@MainActor
@Suite("Viewfinder aids")
struct ViewfinderAidsModelTests {
    private func model(gpu: Bool = true) -> (ViewfinderAidsModel, Counter) {
        let aids = ViewfinderAidsModel(isGPUAvailable: gpu)
        aids.setPreviewStyle(.camera)  // PhotoPreviewTests cover the photo's exposure; these are about the aids
        let changes = Counter()
        aids.analysisChanged = { changes.calls += 1 }
        return (aids, changes)
    }

    @MainActor final class Counter { var calls = 0 }

    @Test func peakingIsOnByDefaultButOnlyShownWhileFocusingByHand() {
        let (aids, _) = model()
        #expect(aids.peakingShow == .inMF)
        #expect(aids.viewfinderSettings(isAutofocus: true, mode: .photo) == nil)
        #expect(aids.viewfinderSettings(isAutofocus: false, mode: .photo)?.outlines == true)
    }

    @Test func eachShowOptionDecidesWhenPeakingIsShown() {
        let (aids, changes) = model()
        let expected: [PeakingShow: (inAutofocus: Bool, inManual: Bool)] = [
            .off: (false, false), .inMF: (false, true), .always: (true, true),
        ]
        for show in PeakingShow.allCases {
            let (inAutofocus, inManual) = expected[show] ?? (false, false)
            aids.setPeakingShow(show)
            #expect(aids.isPeakingShown(isAutofocus: true) == inAutofocus)
            #expect(aids.isPeakingShown(isAutofocus: false) == inManual)
            #expect((aids.viewfinderSettings(isAutofocus: true, mode: .photo)?.outlines ?? false) == inAutofocus)
            #expect((aids.viewfinderSettings(isAutofocus: false, mode: .photo)?.outlines ?? false) == inManual)
        }
        #expect(changes.calls == 3)  // each step is a change: off, back to In MF, always
    }

    @Test func lowPowerModeBringsBackTheChosenPeakingOption() {
        for show in [PeakingShow.inMF, .always] {
            let (aids, _) = model()
            aids.setPeakingShow(show)
            #expect(aids.lowPowerModeChanged(true) != nil)
            #expect(!aids.isPeakingShown(isAutofocus: false) && !aids.isPeakingShown(isAutofocus: true))
            #expect(aids.peakingShow == show)
            _ = aids.lowPowerModeChanged(false)
            #expect(aids.peakingShow == show)
            #expect(aids.isPeakingShown(isAutofocus: true) == (show == .always))
            #expect(aids.isPeakingShown(isAutofocus: false))
        }
    }

    @Test func heatBringsBackTheChosenPeakingOption() {
        let (aids, _) = model()
        aids.setPeakingShow(.always)
        _ = aids.pressureChanged(from: .nominal, to: .serious, lowPowerModeIsOn: false)
        #expect(!aids.isPeakingShown(isAutofocus: true))
        _ = aids.pressureChanged(from: .serious, to: .nominal, lowPowerModeIsOn: false)
        #expect(aids.peakingShow == .always && aids.isPeakingShown(isAutofocus: true))
    }

    @Test func chosenPeakingWhilePausedIsTheUsersAndStaysOnWhenThePauseEnds() {
        let (aids, _) = model()
        _ = aids.lowPowerModeChanged(true)
        aids.setPeakingShow(.always)
        #expect(aids.isPeakingShown(isAutofocus: true))
        _ = aids.lowPowerModeChanged(false)
        #expect(aids.peakingShow == .always && aids.isPeakingShown(isAutofocus: true))
    }

    @Test func offStaysOffThroughAPause() {
        let (aids, _) = model()
        aids.setPeakingShow(.off)
        #expect(aids.lowPowerModeChanged(true) == nil)
        _ = aids.lowPowerModeChanged(false)
        #expect(aids.peakingShow == .off)
    }

    @Test func afSquaresAreOffByDefaultAndOnlyShownInAutofocus() {
        let (aids, changes) = model()
        #expect(!aids.isFocusAreasEnabled)
        aids.setPeakingShow(.off)
        aids.setFocusAreasEnabled(true)
        #expect(changes.calls == 2)
        #expect(aids.viewfinderSettings(isAutofocus: true, mode: .photo)?.focusAreas == true)
        #expect(aids.viewfinderSettings(isAutofocus: true, mode: .photo)?.needsFullResolution == true)
        #expect(aids.viewfinderSettings(isAutofocus: false, mode: .photo) == nil)
    }

    @Test func heatPausesAFSquaresWithPeaking() {
        let (aids, _) = model()
        aids.setFocusAreasEnabled(true)
        _ = aids.pressureChanged(from: .nominal, to: .serious, lowPowerModeIsOn: false)
        #expect(!aids.isFocusAreasEnabled)
        _ = aids.pressureChanged(from: .serious, to: .nominal, lowPowerModeIsOn: false)
        #expect(aids.isFocusAreasEnabled)
    }

    @Test func lowPowerModeSwitchesAFSquaresOffAndBackOn() {
        let (aids, _) = model()
        aids.setPeakingShow(.off)
        aids.setFocusAreasEnabled(true)
        #expect(aids.lowPowerModeChanged(true) != nil)
        #expect(!aids.isFocusAreasEnabled)
        #expect(aids.viewfinderSettings(isAutofocus: true, mode: .photo) == nil)
        _ = aids.lowPowerModeChanged(false)
        #expect(aids.isFocusAreasEnabled)
    }

    @Test func afSquaresSavedOnComeBackOn() {
        let (aids, changes) = model()
        var saved = SavedSettings()
        saved.isFocusAreasEnabled = true
        aids.restore(saved)
        #expect(aids.isFocusAreasEnabled)
        #expect(changes.calls == 0)  // the caller sends the analysis once after restoring
        aids.restore(SavedSettings())  // nothing saved for it: stays as it was
        #expect(aids.isFocusAreasEnabled)
    }

    @Test func withoutTheGPUPeakingZebrasAndTheMagnifierStayOff() {
        let (aids, changes) = model(gpu: false)
        aids.setPeakingShow(.always)
        aids.setZebraEnabled(true)
        aids.setFocusAreasEnabled(true)
        #expect(aids.peakingShow == .off && !aids.isZebraEnabled && !aids.isFocusAreasEnabled)
        #expect(!aids.isMagnifierAvailable)
        #expect(changes.calls == 0)

        var saved = SavedSettings()
        saved.peakingShow = .always
        saved.isZebraEnabled = true
        saved.isFocusAreasEnabled = true
        aids.restore(saved)
        #expect(aids.peakingShow == .off && !aids.isZebraEnabled && !aids.isFocusAreasEnabled)
    }

    @Test func onlyARealChangeAsksForNewAnalysis() {
        let (aids, changes) = model()
        aids.setZebraLevel(aids.zebraLevel)
        aids.setPeakingMode(aids.peakingMode)
        #expect(changes.calls == 0)
        aids.setZebraEnabled(true)
        #expect(changes.calls == 1)
        #expect(aids.viewfinderSettings(isAutofocus: true, mode: .photo)?.zebras == aids.zebraLevel)
    }

    @Test func holdingTheRailMagnifiesOnlyWhileMAGIsOn() {
        let (aids, _) = model()
        aids.focusRailTouched(true)
        #expect(aids.isMagnifying)
        #expect(aids.viewfinderSettings(isAutofocus: true, mode: .photo)?.magnifier != nil)
        aids.setMagnifierEnabled(false)
        #expect(!aids.isMagnifying)
    }

    @Test func theMagnifyPointStaysInsideThePicture() {
        let (aids, _) = model()
        aids.setMagnifyPoint(CGPoint(x: -1, y: 2))
        #expect(aids.magnifyPoint == CGPoint(x: 0, y: 1))
    }

    @Test func lowPowerModeSwitchesTheAidsOffAndBackOn() {
        let (aids, _) = model()
        aids.setHistogramEnabled(true)
        aids.setZebraEnabled(true)
        #expect(aids.lowPowerModeChanged(true) != nil)
        #expect(!aids.isHistogramEnabled && !aids.isPeakingOn && !aids.isZebraEnabled)
        #expect(aids.lowPowerModeChanged(false) == nil)
        #expect(aids.isHistogramEnabled && aids.isPeakingOn && aids.isZebraEnabled)
    }

    @Test func lowPowerModeSaysNothingWhenNothingWasOn() {
        let (aids, _) = model()
        aids.setPeakingShow(.off)
        #expect(aids.lowPowerModeChanged(true) == nil)
    }

    @Test func heatPausesPeakingAndZebrasButLeavesTheHistogram() {
        let (aids, _) = model()
        aids.setHistogramEnabled(true)
        aids.setZebraEnabled(true)
        #expect(aids.pressureChanged(from: .nominal, to: .serious, lowPowerModeIsOn: false) != nil)
        #expect(aids.isHistogramEnabled && !aids.isPeakingOn && !aids.isZebraEnabled)
        #expect(aids.pressureChanged(from: .serious, to: .nominal, lowPowerModeIsOn: false) != nil)
        #expect(aids.isPeakingOn && aids.isZebraEnabled)
    }
}

/// Subject autofocus's switch, its pauses and what it's told about.
@MainActor
@Suite("Subject autofocus aid")
struct SubjectFocusAidTests {
    private func aids() -> ViewfinderAidsModel {
        let aids = ViewfinderAidsModel(isGPUAvailable: true)
        aids.setPreviewStyle(.camera)  // its pauses have messages of their own: PhotoPreviewTests
        return aids
    }

    @Test func itIsOnByDefaultAndWantedInContinuousAutofocus() {
        let a = aids()
        #expect(a.isSubjectFocusEnabled)
        #expect(a.subjectFocusNeed(isAutofocus: true).detecting)
        #expect(a.subjects.isActive)
    }

    @Test func itIsNotWantedWhileFocusingByHand() {
        let a = aids()
        #expect(a.subjectFocusNeed(isAutofocus: true).detecting)
        #expect(!a.subjectFocusNeed(isAutofocus: false).detecting)
        #expect(!a.subjects.isActive)
    }

    @Test func itPausesWhilePhotosAreDeveloped() {
        let a = aids()
        var changes = 0
        a.analysisChanged = { changes += 1 }
        a.setAnalysisPaused(true)
        #expect(!a.subjectFocusNeed(isAutofocus: true).detecting)
        a.setAnalysisPaused(false)
        #expect(a.subjectFocusNeed(isAutofocus: true).detecting)
        #expect(changes == 2)
    }

    @Test func thePauseKeepsTheFaceOutputAttached() {
        let a = aids()
        a.setAnalysisPaused(true)
        #expect(a.subjectFocusNeed(isAutofocus: true) == SubjectNeed(detecting: false, faceOutput: true))
    }

    @Test func theFaceOutputGoesWhenSubjectFocusIsOffOrByHand() {
        let a = aids()
        #expect(!a.subjectFocusNeed(isAutofocus: false).faceOutput)
        a.setSubjectFocusEnabled(false)
        #expect(!a.subjectFocusNeed(isAutofocus: true).faceOutput)
    }

    @Test func offInSETMeansNeverWanted() {
        let a = aids()
        a.setSubjectFocusEnabled(false)
        #expect(!a.subjectFocusNeed(isAutofocus: true).detecting)
    }

    @Test func lowPowerModePausesItAndBringsItBackWithoutAMessage() {
        let a = aids()
        a.setHistogramEnabled(false)
        a.setPeakingShow(.off)
        #expect(a.lowPowerModeChanged(true) == nil)  // nothing the user sees was switched off
        #expect(!a.subjectFocusNeed(isAutofocus: true).detecting)
        #expect(a.lowPowerModeChanged(false) == nil)
        #expect(a.subjectFocusNeed(isAutofocus: true).detecting)
    }

    @Test func lowPowerModeStillTellsAboutTheAidsThatShow() {
        let a = aids()
        a.setHistogramEnabled(true)
        #expect(a.lowPowerModeChanged(true) != nil)
        #expect(!a.isSubjectFocusEnabled)
    }

    @Test func heatPausesItAndCoolingBringsItBack() {
        let a = aids()
        a.setPeakingShow(.off)
        #expect(a.pressureChanged(from: .nominal, to: .serious, lowPowerModeIsOn: false) == nil)
        #expect(!a.subjectFocusNeed(isAutofocus: true).detecting)
        #expect(a.pressureChanged(from: .serious, to: .nominal, lowPowerModeIsOn: false) == nil)
        #expect(a.subjectFocusNeed(isAutofocus: true).detecting)
    }

    @Test func aChoiceMadeInSETSurvivesLowPowerMode() {
        let a = aids()
        _ = a.lowPowerModeChanged(true)
        a.setSubjectFocusEnabled(true)  // switched back on by hand
        _ = a.lowPowerModeChanged(false)
        #expect(a.isSubjectFocusEnabled)
        a.setSubjectFocusEnabled(false)
        _ = a.lowPowerModeChanged(true)
        _ = a.lowPowerModeChanged(false)
        #expect(!a.isSubjectFocusEnabled)
    }

    @Test func itIsSavedAndRestored() {
        let a = aids()
        a.restore(SavedSettings(isSubjectFocusEnabled: false))
        #expect(!a.isSubjectFocusEnabled)
        a.restore(SavedSettings())
        #expect(!a.isSubjectFocusEnabled)
    }
}
