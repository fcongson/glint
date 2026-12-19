import Testing

@testable import Glint

struct ReconfigureSettlingTests {
    @Test func aManualShotRightAfterAReconfigureWaitsTheFullSecond() {
        #expect(ReconfigureSettling.delay(sinceReconfigured: 0, customExposure: true) == 1)
    }

    @Test func itWaitsOnlyForWhatIsLeft() {
        #expect(ReconfigureSettling.delay(sinceReconfigured: 0.25, customExposure: true) == 0.75)
    }

    @Test func aShotAfterTheSecondDoesNotWait() {
        #expect(ReconfigureSettling.delay(sinceReconfigured: 1, customExposure: true) == 0)
        #expect(ReconfigureSettling.delay(sinceReconfigured: 600, customExposure: true) == 0)
    }

    @Test func autoExposureHasNothingToIgnoreSoItNeverWaits() {
        #expect(ReconfigureSettling.delay(sinceReconfigured: 0, customExposure: false) == 0)
    }

    @Test func aClockThatWentBackwardsStillWaitsNoLongerThanASecond() {
        #expect(ReconfigureSettling.delay(sinceReconfigured: -5, customExposure: true) == 1)
    }
}
