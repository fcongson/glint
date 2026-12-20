import CoreImage
import Testing

@testable import Glint

@Suite("Input spaces")
struct InputSpaceTests {
    private let context = CIContext(options: [.useSoftwareRenderer: true])
    private let p3 = CGColorSpace(name: CGColorSpace.displayP3) ?? CGColorSpaceCreateDeviceRGB()

    /// The pixel a one-colour Display P3 image comes out as through `table` read in `space` (8-bit values, 0…1).
    private func render(_ colour: [CGFloat], through table: LookTable, in space: InputSpace) throws -> [CGFloat] {
        let input = try #require(CIColor(red: colour[0], green: colour[1], blue: colour[2], alpha: 1, colorSpace: p3))
        let image = CIImage(color: input).cropped(to: CGRect(x: 0, y: 0, width: 4, height: 4))
        var pixel = [UInt8](repeating: 0, count: 4)
        context.render(
            image.applying(table, in: space), toBitmap: &pixel, rowBytes: 4,
            bounds: CGRect(x: 0, y: 0, width: 1, height: 1), format: .RGBA8, colorSpace: p3)
        return pixel.prefix(3).map { CGFloat($0) / 255 }
    }

    /// A table that sends red, green, blue to green, blue, red, so the result depends on which values it was given.
    private func rotating(size: Int = 17) throws -> LookTable {
        var lines = ["LUT_3D_SIZE \(size)"]
        let top = Float(size - 1)
        for b in 0..<size {
            for g in 0..<size {
                for r in 0..<size { lines.append("\(Float(g) / top) \(Float(b) / top) \(Float(r) / top)") }
            }
        }
        return try CubeParser.parse(lines.joined(separator: "\n"))
    }

    private func close(_ a: [CGFloat], _ b: [CGFloat], within tolerance: CGFloat = 0.012) -> Bool {
        zip(a, b).allSatisfy { abs($0 - $1) <= tolerance }
    }

    @Test func eachSpaceHasANameAnExplanationAndASpaceToRead() {
        #expect(Set(InputSpace.allCases.map(\.name)).count == InputSpace.allCases.count)
        #expect(InputSpace.allCases.allSatisfy { !$0.explanation.isEmpty })
        #expect(InputSpace.glintNeutral.colorSpace.name as String? == CGColorSpace.displayP3 as String)
        #expect(InputSpace.srgb.colorSpace.name as String? == CGColorSpace.sRGB as String)
    }

    /// Colours that are inside sRGB too, so an sRGB table has nothing to bring in.
    @Test func anIdentityTableLeavesInGamutColoursAloneInEverySpace() throws {
        let identity = try CubeParser.parse(CubeParserTests.identityText(size: 17))
        for space in InputSpace.allCases where !space.isLog {
            for colour: [CGFloat] in [[0.4, 0.5, 0.6], [0.5, 0.5, 0.5], [0.7, 0.55, 0.4], [0, 0, 0], [1, 1, 1]] {
                let out = try render(colour, through: identity, in: space)
                #expect(close(out, colour), "\(space) \(colour) came out \(out)")
            }
        }
    }

    @Test func greysComeOutTheSameWhicheverSpaceIsRead() throws {
        // Display P3 and sRGB share a tone curve, so a grey ramp is where the spaces must agree.
        let table = try rotating()
        for level: CGFloat in [0.1, 0.25, 0.5, 0.75, 0.9] {
            let neutral = try render([level, level, level], through: table, in: .glintNeutral)
            let srgb = try render([level, level, level], through: table, in: .srgb)
            #expect(close(neutral, srgb), "grey \(level): \(neutral) against \(srgb)")
            #expect(close(neutral, [level, level, level]), "a rotating table leaves a grey as it was")
        }
    }

    @Test func aColourIsLookedUpInTheSpaceTheTableAsksFor() throws {
        let table = try rotating()
        let colour: [CGFloat] = [0.8, 0.3, 0.2]
        let neutral = try render(colour, through: table, in: .glintNeutral)
        #expect(close(neutral, [0.3, 0.2, 0.8], within: 0.01), "Display P3 values rotated as they are: \(neutral)")
        let srgb = try render(colour, through: table, in: .srgb)
        #expect(!close(srgb, neutral, within: 0.02), "an sRGB table sees different numbers for the same colour")
    }

    @Test func onlyTheLogSpaceNeedsConverting() {
        #expect(InputSpace.allCases.filter(\.isLog) == [.fLog2])
    }

    @Test func fujifilmFLog2FilesAreRecognisedByTheirHeaderOrTheirName() {
        let header = "#title:FLog2_to_ACROS\n#Gamma:F-Log2 to ACROS\nLUT_3D_SIZE 33"
        #expect(InputSpace.guess(fromText: header, fileName: "a.cube") == .fLog2)
        #expect(InputSpace.guess(fromText: "LUT_3D_SIZE 33", fileName: "FLog2_to_PROVIA_33grid_V.1.00.cube") == .fLog2)
        #expect(InputSpace.guess(fromText: "#Gamma:f-log2 TO Velvia", fileName: "x.cube") == .fLog2)
    }

    @Test func otherFilesAreNotTakenForFLog2() {
        #expect(InputSpace.guess(fromText: "#Gamma:F-Log2C to ACROS\nLUT_3D_SIZE 33", fileName: "a.cube") == .srgb)
        #expect(InputSpace.guess(fromText: "#Gamma:F-Log to ETERNA\nLUT_3D_SIZE 33", fileName: "a.cube") == .srgb)
        #expect(InputSpace.guess(fromText: "TITLE \"Warm\"\nLUT_3D_SIZE 17", fileName: "Warm.cube") == .srgb)
        #expect(InputSpace.guess(fromText: "LUT_3D_SIZE 33", fileName: "FLog2C_to_PROVIA.cube") == .srgb)
    }

    @Test func aColourOutsideSRGBIsBroughtInsideItByAnSRGBTable() throws {
        let identity = try CubeParser.parse(CubeParserTests.identityText(size: 17))
        let saturated: [CGFloat] = [1, 0, 0]  // pure Display P3 red, beyond sRGB
        #expect(close(try render(saturated, through: identity, in: .glintNeutral), saturated))
        #expect(!close(try render(saturated, through: identity, in: .srgb), saturated, within: 0.03))
    }

    @Test func aCurveIsAppliedToEachChannel() throws {
        let curve = try CubeParser.parse("LUT_1D_SIZE 3\n0 0 0\n0.25 0.25 0.25\n1 1 1")
        // Halfway through the curve is 0.25, so a 0.5 grey comes out darker.
        let out = try render([0.5, 0.5, 0.5], through: curve, in: .glintNeutral)
        #expect(close(out, [0.25, 0.25, 0.25], within: 0.02), "\(out)")
        #expect(close(try render([1, 1, 1], through: curve, in: .glintNeutral), [1, 1, 1]))
    }

    @Test func aDomainIsScaledOntoTheTableBeforeTheLookup() throws {
        // An identity cube over 0…2: a 0.5 input sits a quarter of the way along, so comes out as 0.25.
        let text = CubeParserTests.identityText(size: 17, header: "DOMAIN_MIN 0 0 0\nDOMAIN_MAX 2 2 2")
        let out = try render([0.5, 0.5, 0.5], through: try CubeParser.parse(text), in: .glintNeutral)
        #expect(close(out, [0.25, 0.25, 0.25], within: 0.02), "\(out)")
    }
}
