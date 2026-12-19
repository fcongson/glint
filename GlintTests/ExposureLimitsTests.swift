import Testing

@testable import Glint

struct ExposureLimitsTests {
    /// iPhone 15 Pro's main camera, as measured.
    private let main = ExposureLimits(minISO: 55, maxISO: 12320, fastestShutter: 1.5e-5, slowestShutter: 1)

    @Test func theRulersStartWithTheWholeRangeBeforeACameraReports() {
        let none = ExposureLimits()
        #expect(none.shutterStops() == ExposureScale.shutterDenominators)
        #expect(none.isoStops.first == 50)
    }

    @Test func isoStopsKeepToTheFormatsRange() {
        #expect(main.isoStops.first == 64)
        #expect(main.isoStops.last == 10000)
    }

    @Test func aPhoneThatCannotExposeSlowlyDoesNotOfferSlowShutters() {
        let limited = ExposureLimits(minISO: 50, maxISO: 1600, fastestShutter: 1.0 / 8000, slowestShutter: 1.0 / 30)
        #expect(limited.shutterStops().first == 30)
        #expect(limited.shutterStops().last == 8000)
    }

    @Test func videoOffersNothingSlowerThanAFrame() {
        #expect(main.shutterStops(frameRate: 24).first == 25)
        #expect(main.shutterStops(frameRate: 30).first == 30)
        #expect(main.shutterStops(frameRate: 60).first == 60)
        #expect(main.shutterStops().first == 8)
    }

    @Test func thePhotoRulerKeepsFullStopsOnAFilteredList() {
        let full = main.shutterStops(frameRate: 24).filter { ExposureScale.isFullStopShutter(denominator: $0) }
        #expect(full == [30, 60, 125, 250, 500, 1000, 2000, 4000, 8000])
    }
}
