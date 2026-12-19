import CoreImage
import Foundation
import ImageIO
import Testing
import UIKit

@testable import Glint

/// Outside the suite it gates: a suite's trait can't refer to the suite itself.
#if targetEnvironment(simulator)
    private let runsOnDevice = false
#else
    private let runsOnDevice = true
#endif

struct WarmUpBundleTests {
    @Test func theWarmUpDNGIsBundled() {
        #expect(Bundle.main.url(forResource: "WarmUp", withExtension: "dng") != nil)
    }
}

/// The tiny DNG used to prepare RAW decoding at launch has to decode, or the warm-up quietly does nothing.
/// Core Image only decodes RAW on a device, so these run there and are skipped in the Simulator: run the tests
/// on your iPhone after changing the DNG (tools/make_warmup_dng.py).
@Suite(.enabled(if: runsOnDevice, "RAW decoding needs a device"))
struct WarmUpTests {
    private func warmUpDNG() throws -> Data {
        let url = try #require(Bundle.main.url(forResource: "WarmUp", withExtension: "dng"))
        return try Data(contentsOf: url)
    }

    @Test func theWarmUpRAWRendersForReview() throws {
        let image = try #require(ReviewImageRenderer().render(try warmUpDNG(), isRAW: true))
        #expect(image.size.width > 0 && image.size.height > 0)
    }

    /// The path a real shot takes: through the developer's queue, coming back compressed with a thumbnail.
    @Test func theWarmUpRAWReviewsThroughTheDeveloper() async throws {
        let developer = PhotoDeveloper(renderer: ReviewImageRenderer())
        let review = try #require(await developer.review(try warmUpDNG(), isRAW: true))
        let decoded = try #require(UIImage(data: review.data))
        #expect(decoded.size.width > 0 && decoded.size.height > 0)
        #expect(review.thumbnail.size.width > 0 && review.thumbnail.size.height > 0)
    }

    @Test func theWarmUpRAWDevelopsToHEIC() throws {
        #expect(ReviewImageRenderer().developHEIC(from: try warmUpDNG(), aspect: .fourThree) != nil)
    }

    @Test func aLensCropDevelopsTheMiddleOfTheRAW() throws {
        let renderer = ReviewImageRenderer()
        let whole = try #require(renderer.developHEIC(from: try warmUpDNG(), aspect: .fourThree))
        let half = try #require(
            renderer.developHEIC(from: try warmUpDNG(), aspect: .fourThree, crop: CentreCrop(factor: 2)))
        let full = try #require(UIImage(data: whole)).size
        let cropped = try #require(UIImage(data: half)).size
        #expect(cropped == CGSize(width: full.width / 2, height: full.height / 2), "whole frame \(full)")
    }

    /// A small downscaled copy of a HEIC as RGBA bytes in Display P3.
    private func thumbnailPixels(of heic: Data) throws -> [UInt8] {
        let source = try #require(CGImageSourceCreateWithData(heic as CFData, nil))
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: 32,
        ]
        let image = try #require(CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary))
        let space = try #require(CGColorSpace(name: CGColorSpace.displayP3))
        var pixels = [UInt8](repeating: 0, count: image.width * image.height * 4)
        let context = try #require(
            CGContext(
                data: &pixels, width: image.width, height: image.height, bitsPerComponent: 8,
                bytesPerRow: image.width * 4, space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return pixels
    }

    /// The average of a HEIC's pixels, each channel 0…1, from a small downscaled copy.
    private func averageColour(of heic: Data) throws -> [Double] {
        let pixels = try thumbnailPixels(of: heic)
        let count = Double(pixels.count / 4)
        return (0..<3).map { channel in
            stride(from: channel, to: pixels.count, by: 4).reduce(0.0) { $0 + Double(pixels[$1]) } / count / 255
        }
    }

    @Test func aLookChangesTheDevelopedPixelsAndNeutralDoesNot() throws {
        let renderer = ReviewImageRenderer()
        let plain = try averageColour(of: try #require(renderer.developHEIC(from: try warmUpDNG(), aspect: .fourThree)))
        let neutral = try averageColour(
            of: try #require(renderer.developHEIC(from: try warmUpDNG(), aspect: .fourThree, look: .neutral)))
        let muted = try averageColour(
            of: try #require(renderer.developHEIC(from: try warmUpDNG(), aspect: .fourThree, look: .muted)))
        #expect(plain == neutral)
        #expect(zip(plain, muted).contains { abs($0 - $1) > 0.005 }, "plain \(plain), muted \(muted)")
    }

    @Test func monoDevelopsToGrey() throws {
        let mono = try averageColour(
            of: try #require(
                ReviewImageRenderer().developHEIC(from: try warmUpDNG(), aspect: .fourThree, look: .mono)))
        #expect(abs(mono[0] - mono[1]) < 0.02 && abs(mono[1] - mono[2]) < 0.02, "\(mono)")
    }

    @Test func aDevelopedLookIsNamedInTheHEICsMetadata() throws {
        let heic = try #require(
            ReviewImageRenderer().developHEIC(from: try warmUpDNG(), aspect: .fourThree, look: .standard))
        let source = try #require(CGImageSourceCreateWithData(heic as CFData, nil))
        let properties = try #require(CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any])
        let exif = try #require(properties[kCGImagePropertyExifDictionary] as? [CFString: Any])
        #expect(Look.fromComment(exif[kCGImagePropertyExifUserComment] as? String) == .standard, "\(exif)")
    }

    /// Records what Core Image's RAW output looks like, for choosing input transforms for imported looks later.
    @Test func theRAWOutputColourSpaceIsRecorded() throws {
        let filter = try #require(CIRAWFilter(imageData: try warmUpDNG(), identifierHint: "com.adobe.raw-image"))
        filter.boostAmount = 0
        let image = try #require(filter.outputImage)
        let name = image.colorSpace.flatMap { $0.name as String? } ?? "none"
        print("RAW-OUTPUT-SPACE name=\(name) extent=\(image.extent)")
        #expect(image.extent.width > 0)
    }
}
