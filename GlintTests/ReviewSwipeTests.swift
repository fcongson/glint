import CoreGraphics
import Testing

@testable import Glint

@Suite("Review swipe")
struct ReviewSwipeTests {
    private let far = ReviewSwipe.distance * 2

    @Test func upShowsTheDetailsAndDownHidesThem() {
        #expect(ReviewSwipe(translation: CGSize(width: 0, height: -far))?.showsDetails == true)
        #expect(ReviewSwipe(translation: CGSize(width: 0, height: far))?.showsDetails == false)
    }

    @Test func aShortDragIsNotASwipe() {
        #expect(ReviewSwipe(translation: CGSize(width: 0, height: -(ReviewSwipe.distance - 1))) == nil)
    }

    @Test func aPageTurnIsNotASwipe() {
        #expect(ReviewSwipe(translation: CGSize(width: far, height: -far)) == nil)
    }
}
