import CoreGraphics
import Testing

@testable import Glint

@Suite("Tool row choices")
struct ToolRowChoicesTests {
    private func choices(_ control: ToolRowControl, aspect: AspectRatio = .fourThree) -> ToolRowChoices? {
        ToolRowChoices(control: control, fileType: .heic, aspect: aspect, look: .standard, flash: .auto)
    }

    @Test func onlyTheControlsWithMoreThanTwoSettingsHaveChoices() {
        for control in ToolRowControl.allCases {
            let has = choices(control) != nil
            #expect(has == [.fileType, .aspect, .look, .flash].contains(control), "\(control)")
        }
    }

    @Test func listsEverySettingInOrderAndMarksTheCurrentOne() throws {
        let aspect = try #require(choices(.aspect, aspect: .oneOne))
        #expect(aspect.options.map(\.title) == ["4:3", "3:2", "1:1", "16:9"])
        #expect(aspect.selected == 2)
        #expect(try #require(choices(.fileType)).selected == 1)
        #expect(try #require(choices(.flash)).options.map(\.title) == ["Off", "Auto", "On"])
        #expect(try #require(choices(.flash)).selected == 1)
        let looks = try #require(choices(.look))
        #expect(looks.options.map(\.title) == ["Neutral", "Standard", "Muted", "Mono"])
        #expect(looks.selected == 1)
    }

    @Test func aTouchPicksTheOptionWhoseShareOfTheTrackItIsOn() throws {
        let aspect = try #require(choices(.aspect))
        #expect(
            [0, 0.24, 0.26, 0.49, 0.51, 0.74, 0.76, 1].map { aspect.index(atFraction: $0) } == [0, 0, 1, 1, 2, 2, 3, 3])
    }

    @Test func aDragPastEitherEndPicksTheFirstOrLast() throws {
        let flash = try #require(choices(.flash))
        #expect(flash.index(atFraction: -2) == 0)
        #expect(flash.index(atFraction: 5) == 2)
    }

    @Test func aFingerIsMappedThroughTheSlidersFrameOnScreen() throws {
        let flash = try #require(choices(.flash))
        let frame = CGRect(x: 200, y: 700, width: 174, height: 40)  // three stops of 58
        #expect([150, 210, 270, 340, 500].map { flash.index(atX: $0, in: frame) } == [0, 0, 1, 2, 2])
        #expect(flash.index(atX: 250, in: .zero) == nil, "nothing to map to before the slider is laid out")
    }

    @Test func aVoiceOverSwipeStepsToTheNextOptionAndStopsAtEitherEnd() throws {
        let aspect = try #require(choices(.aspect, aspect: .threeTwo))
        #expect(aspect.index(steppingBy: 1) == 2)
        #expect(aspect.index(steppingBy: -1) == 0)
        #expect(try #require(choices(.aspect)).index(steppingBy: -1) == nil)
        #expect(try #require(choices(.aspect, aspect: .sixteenNine)).index(steppingBy: 1) == nil)
    }
}
