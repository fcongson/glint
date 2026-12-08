import CoreGraphics
import Testing

@testable import Glint

struct CentreCropTests {
    private let half = CentreCrop(factor: 2)
    private let frame = CGSize(width: 4032, height: 3024)

    @Test func keepsTheMiddle() {
        #expect(half.rect(in: frame) == CGRect(x: 1008, y: 756, width: 2016, height: 1512))
        #expect(CentreCrop.whole.rect(in: frame) == CGRect(origin: .zero, size: frame))
    }

    @Test func somethingIsInThePictureWhenItsMiddleIs() {
        #expect(half.keeps(CGRect(x: 0.4, y: 0.4, width: 0.2, height: 0.2)))
        #expect(!half.keeps(CGRect(x: 0, y: 0.4, width: 0.2, height: 0.2)))
        #expect(CentreCrop.whole.keeps(CGRect(x: 0, y: 0.4, width: 0.2, height: 0.2)))
    }

    @Test func pointsMoveOutFromTheCentre() {
        let size = CGSize(width: 300, height: 400)
        #expect(half.enlarged(CGPoint(x: 150, y: 200), in: size) == CGPoint(x: 150, y: 200))
        #expect(half.enlarged(CGPoint(x: 75, y: 100), in: size) == .zero)
        let box = half.enlarged(CGRect(x: 100, y: 150, width: 50, height: 60), in: size)
        #expect(box == CGRect(x: 50, y: 100, width: 100, height: 120))
    }

    @Test func theSavedSizeIsTheLensCropThenTheAspect() throws {
        let full = try #require(PhotoProcessor.savedSize(width: 4032, height: 3024, aspect: .fourThree, crop: half))
        #expect(full == (2016, 1512))
        let square = try #require(PhotoProcessor.savedSize(width: 4032, height: 3024, aspect: .oneOne, crop: half))
        #expect(square == (1512, 1512))
    }
}
