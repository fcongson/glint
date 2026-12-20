import CoreGraphics
import Testing

@testable import Glint

@Suite("Look preview")
struct LookPreviewTests {
    private func pixels(_ image: CGImage) -> [UInt8] {
        var data = [UInt8](repeating: 0, count: image.width * image.height * 4)
        let space = CGColorSpace(name: CGColorSpace.displayP3) ?? CGColorSpaceCreateDeviceRGB()
        let context = CGContext(
            data: &data, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4,
            space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        context?.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return data
    }

    private func meanDifference(_ a: CGImage, _ b: CGImage) -> Double {
        let left = pixels(a), right = pixels(b)
        let total = zip(left, right).reduce(0) { $0 + abs(Int($1.0) - Int($1.1)) }
        return Double(total) / Double(left.count)
    }

    @Test func theChartHasItsSizeAndIsNotBlank() throws {
        let chart = try #require(LookPreview.original())
        #expect(chart.width == LookPreview.width && chart.height == LookPreview.height)
        #expect(Set(pixels(chart)).count > 50)
    }

    @Test func anIdentityTableLeavesTheChartAsItWas() async throws {
        let identity = try CubeParser.parse(CubeParserTests.identityText(size: 17))
        let original = try #require(LookPreview.original())
        let after = try #require(await LookPreview.applying(identity, in: .glintNeutral))
        #expect(meanDifference(original, after) < 1.5)
    }

    @Test func aRealLookChangesTheChart() async throws {
        let table = try #require(LookTables.shared.table(for: .mono))
        let original = try #require(LookPreview.original())
        let after = try #require(await LookPreview.applying(table, in: .glintNeutral))
        #expect(meanDifference(original, after) > 5)
    }

    @Test func aLogLookIsConvertedBeforeItIsShown() async throws {
        let identity = try CubeParser.parse(CubeParserTests.identityText(size: 17))
        let original = try #require(LookPreview.original())
        let asLog = try #require(await LookPreview.applying(identity, in: .fLog2))
        #expect(
            meanDifference(original, asLog) > 20, "an identity table read as log footage is a very different picture")
    }
}
