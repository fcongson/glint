import Testing

@testable import Glint

@Suite("Viewfinder aid pauses")
struct ViewfinderAidPausesTests {
    private let all = ViewfinderAids(histogram: true, peaking: true, focusAreas: true, zebras: true)
    private let none = ViewfinderAids()
    private let hot = SystemPressure.serious.pausedAids

    @Test func lowPowerSwitchesOffWhatIsOnAndBringsItBack() {
        var pauses = ViewfinderAidPauses()
        let on = ViewfinderAids(histogram: true, zebras: true)
        #expect(pauses.lowPowerBegan(enabled: on) == on)
        #expect(pauses.lowPowerEnded() == on)
        #expect(pauses.lowPowerEnded() == none)  // only once
    }

    @Test func lowPowerWithNothingOnDoesNothing() {
        var pauses = ViewfinderAidPauses()
        #expect(pauses.lowPowerBegan(enabled: none) == none)
        #expect(pauses.lowPowerEnded() == none)
    }

    @Test func anAidTheUserSwitchedIsLeftAsTheyLeftIt() {
        var pauses = ViewfinderAidPauses()
        _ = pauses.lowPowerBegan(enabled: all)
        pauses.userChose(.peaking)  // turned back on by hand during Low Power Mode
        #expect(pauses.lowPowerEnded() == ViewfinderAids(histogram: true, focusAreas: true, zebras: true))
    }

    @Test func pressureLeavesTheHistogramAlone() {
        var pauses = ViewfinderAidPauses()
        let heavy = ViewfinderAids(peaking: true, focusAreas: true, zebras: true)
        #expect(pauses.pressureBegan(pausing: hot, enabled: all) == heavy)
        #expect(pauses.pressureEased(allowing: hot, lowPowerModeIsOn: false) == heavy)
        #expect(pauses.pressureEased(allowing: hot, lowPowerModeIsOn: false) == none)
    }

    @Test func pressureWithOnlyTheHistogramOnDoesNothing() {
        var pauses = ViewfinderAidPauses()
        #expect(pauses.pressureBegan(pausing: hot, enabled: ViewfinderAids(histogram: true)) == none)
        #expect(pauses.pressureEased(allowing: hot, lowPowerModeIsOn: false) == none)
    }

    /// Hot, then Low Power Mode comes on (nothing left for it to pause), then it cools: Low Power Mode keeps the
    /// aids off, and they come back when it ends.
    @Test func pressureEasingDuringLowPowerHandsItsAidsOver() {
        var pauses = ViewfinderAidPauses()
        let heavy = ViewfinderAids(peaking: true, focusAreas: true, zebras: true)
        _ = pauses.pressureBegan(pausing: hot, enabled: heavy)
        #expect(pauses.lowPowerBegan(enabled: none) == none)
        #expect(pauses.pressureEased(allowing: hot, lowPowerModeIsOn: true) == none)
        #expect(pauses.lowPowerEnded() == heavy)
    }

    @Test func theUsersChoiceClearsAPressurePauseToo() {
        var pauses = ViewfinderAidPauses()
        _ = pauses.pressureBegan(pausing: hot, enabled: ViewfinderAids(peaking: true, zebras: true))
        pauses.userChose(.zebras)
        #expect(pauses.pressureEased(allowing: hot, lowPowerModeIsOn: false) == ViewfinderAids(peaking: true))
    }

    /// AF squares switched by hand are the user's, whichever reason had them off.
    @Test func theUsersChoiceOfAFSquaresClearsBothPauses() {
        var pauses = ViewfinderAidPauses()
        let squares = ViewfinderAids(focusAreas: true)
        _ = pauses.pressureBegan(pausing: hot, enabled: squares)
        _ = pauses.lowPowerBegan(enabled: squares)
        pauses.userChose(.focusAreas)
        #expect(pauses.pressureEased(allowing: hot, lowPowerModeIsOn: true) == none)
        #expect(pauses.lowPowerEnded() == none)
    }

    /// Hotter still, then cooling a level at a time: each level gives back only what it took.
    @Test func eachLevelOfPressureBringsBackItsOwnAids() {
        var pauses = ViewfinderAidPauses()
        let on = ViewfinderAids(peaking: true, photoPreview: true), preview = ViewfinderAids(photoPreview: true)
        let hotter = SystemPressure.critical.pausedAids.subtracting(hot)
        #expect(pauses.pressureBegan(pausing: hot, enabled: on) == ViewfinderAids(peaking: true))
        #expect(pauses.pressureBegan(pausing: hotter, enabled: preview) == preview)
        #expect(pauses.pressureEased(allowing: hotter, lowPowerModeIsOn: false) == preview)
        #expect(pauses.pressureEased(allowing: hot, lowPowerModeIsOn: false) == ViewfinderAids(peaking: true))
    }
}
