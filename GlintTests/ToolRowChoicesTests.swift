import CoreGraphics
import Testing

@testable import Glint

@Suite("Tool row choices")
struct ToolRowChoicesTests {
    private func choices(_ control: ToolRowControl, aspect: AspectRatio = .fourThree) -> ToolRowChoices? {
        ToolRowChoices(
            control: control, fileType: .heic, aspect: aspect,
            looks: LookSelection(selected: .standard, choices: Look.builtIn), flash: .auto)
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

    @Test func aFingerSlidesFromTheCurrentOptionByWholeStops() throws {
        let aspect = try #require(choices(.aspect, aspect: .threeTwo))  // index 1 of 4
        #expect(
            [-100, -30, 0, 20, 40, 200].map { aspect.index(from: 1, slidingBy: $0, stopWidth: 58) } == [
                0, 0, 1, 1, 2, 3,
            ])
        #expect(
            aspect.index(from: 1, slidingBy: 40, stopWidth: 0) == nil, "nothing to map to before the slider is laid out"
        )
    }

    @Test func theCurrentOptionOpensAboveTheFingerWhereTheSliderFits() throws {
        let look = try #require(choices(.aspect, aspect: .threeTwo))  // index 1 of 4, a 232-wide slider
        let placed = look.placement(fingerX: 200, rowWidth: 400, margin: 10, stopWidth: 58)
        #expect(placed.slot == 1)
        #expect(placed.leading == 200 - 58 * 1.5)
        #expect(look.arrangement(selectedAt: 1) == [0, 1, 2, 3])
    }

    @Test func nearAnEdgeTheCurrentOptionTakesTheSlotThatKeepsItAboveTheFinger() throws {
        let look = try #require(choices(.aspect, aspect: .threeTwo))
        let right = look.placement(fingerX: 380, rowWidth: 400, margin: 10, stopWidth: 58)
        #expect(right.slot == 3)
        #expect(abs(right.leading - 158) < 0.001, "pushed in from the edge")
        #expect(
            look.arrangement(selectedAt: right.slot) == [2, 3, 0, 1], "the option on its left is still the previous one"
        )
        let left = look.placement(fingerX: 30, rowWidth: 400, margin: 10, stopWidth: 58)
        #expect(left.slot == 0)
        #expect(left.leading == 10)
    }

    @Test func aVoiceOverSwipeStepsToTheNextOptionAndStopsAtEitherEnd() throws {
        let aspect = try #require(choices(.aspect, aspect: .threeTwo))
        #expect(aspect.index(steppingBy: 1) == 2)
        #expect(aspect.index(steppingBy: -1) == 0)
        #expect(try #require(choices(.aspect)).index(steppingBy: -1) == nil)
        #expect(try #require(choices(.aspect, aspect: .sixteenNine)).index(steppingBy: 1) == nil)
    }
}
