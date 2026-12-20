import CoreImage
import Foundation
import ImageIO
import Testing

@testable import Glint

@Suite("Looks")
struct LooksTests {
    private let context = CIContext(options: [.useSoftwareRenderer: true])

    /// The pixel a one-colour image comes out as through `table` (8-bit Display P3 values, 0…1).
    private func render(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, through table: LookTable?) throws -> [CGFloat] {
        let p3 = try #require(CGColorSpace(name: CGColorSpace.displayP3))
        let colour = try #require(CIColor(red: r, green: g, blue: b, alpha: 1, colorSpace: p3))
        let input = CIImage(color: colour).cropped(to: CGRect(x: 0, y: 0, width: 4, height: 4))
        let output = table.map { input.applying($0) } ?? input
        var pixel = [UInt8](repeating: 0, count: 4)
        context.render(
            output, toBitmap: &pixel, rowBytes: 4, bounds: CGRect(x: 0, y: 0, width: 1, height: 1), format: .RGBA8,
            colorSpace: p3)
        return pixel.prefix(3).map { CGFloat($0) / 255 }
    }

    @Test func theLooksHaveDistinctIDsAndNamesAndNeutralHasNoTable() {
        #expect(Set(Look.builtIn.map(\.id)).count == Look.builtIn.count)
        #expect(Set(Look.builtIn.map(\.name)).count == Look.builtIn.count)
        #expect(Look.neutral.resource == nil)
        #expect(Look.builtIn.filter { $0 != .neutral }.allSatisfy { $0.resource != nil })
    }

    @Test func everyBundledLookParsesToA33PointTable() throws {
        for look in Look.builtIn.filter({ $0 != .neutral }) {
            let table = try #require(LookTables.shared.table(for: look), "\(look.name)")
            #expect(table.cubeSize == 33)
        }
        #expect(LookTables.shared.table(for: .neutral) == nil)
    }

    @Test func anImportedLooksTableIsLoadedFromTheStoreKeptAndForgotten() throws {
        let store = LookStore(
            directory: FileManager.default.temporaryDirectory.appendingPathComponent("tables-\(UUID().uuidString)"))
        let look = Look.imported(id: UUID().uuidString, name: "Mine", inputSpace: .srgb)
        let tables = LookTables(bundle: .main, store: store)
        #expect(tables.table(for: look) == nil)
        let table = try CubeParser.parse(CubeParserTests.identityText(size: 3))
        try store.write(table, id: look.id)
        #expect(tables.table(for: look) == table)
        store.remove(id: look.id)
        #expect(tables.table(for: look) == table, "kept once read")
        tables.forget(look.id)
        #expect(tables.table(for: look) == nil)
        #expect(LookTables(bundle: .main).table(for: look) == nil, "no store, no imports")
    }

    @Test func aLogLooksTableIsConvertedOnceKeptAndForgotten() throws {
        let store = LookStore(
            directory: FileManager.default.temporaryDirectory.appendingPathComponent("tables-\(UUID().uuidString)"))
        let tables = LookTables(bundle: .main, store: store)
        let plain = Look.imported(id: UUID().uuidString, name: "Plain", inputSpace: .srgb)
        let log = Look.imported(id: UUID().uuidString, name: "Log", inputSpace: .fLog2)
        let table = try CubeParser.parse(CubeParserTests.identityText(size: 3))
        try store.write(table, id: plain.id)
        try store.write(table, id: log.id)
        let ordinary = try #require(tables.prepared(for: plain))
        #expect(ordinary.table == table && ordinary.space == .srgb)
        let converted = try #require(tables.prepared(for: log))
        #expect(converted.space == .glintNeutral && converted.table.cubeSize == LookBaker.size)
        #expect(tables.prepared(for: log)?.table == converted.table)
        tables.forget(log.id)
        store.remove(id: log.id)
        #expect(tables.prepared(for: log) == nil, "nothing of a deleted look is kept")
        #expect(Look.neutral.inputSpace == .glintNeutral && tables.prepared(for: .neutral) == nil)
    }

    @Test func theDevelopAppliesALooksTableInTheSpaceTheLookAsksFor() throws {
        let tables = LookTables(bundle: .main)
        let asSRGB = Look(
            id: "x", name: "Standard in sRGB", summary: "", short: "X", resource: "GlintStandard", inputSpace: .srgb)
        let saturated = CIImage(color: CIColor(red: 0.9, green: 0.2, blue: 0.1)).cropped(
            to: CGRect(x: 0, y: 0, width: 4, height: 4))
        func pixel(_ look: Look) throws -> [UInt8] {
            let image = ReviewImageRenderer.applying(look, to: saturated, tables: tables)
            var out = [UInt8](repeating: 0, count: 4)
            context.render(
                image, toBitmap: &out, rowBytes: 4, bounds: CGRect(x: 0, y: 0, width: 1, height: 1), format: .RGBA8,
                colorSpace: CGColorSpace(name: CGColorSpace.displayP3))
            return out
        }
        #expect(try pixel(.neutral) == pixel(.neutral))
        let own = try pixel(.standard), other = try pixel(asSRGB)
        #expect(zip(own, other).contains { abs(Int($0) - Int($1)) >= 2 }, "\(own) against \(other)")
        let plain = ReviewImageRenderer.applying(.neutral, to: saturated, tables: tables)
        #expect(plain.extent == saturated.extent)
    }

    @Test func aTableIsReadOnceAndKept() throws {
        let first = try #require(LookTables.shared.table(for: .standard))
        #expect(LookTables.shared.table(for: .standard) == first)
    }

    @Test func anIdentityTableLeavesColoursAlone() throws {
        let identity = try CubeParser.parse(CubeParserTests.identityText(size: 17))
        for colour: [CGFloat] in [[0.2, 0.5, 0.8], [1, 0, 0], [0.5, 0.5, 0.5]] {
            let out = try render(colour[0], colour[1], colour[2], through: identity)
            #expect(zip(out, colour).allSatisfy { abs($0 - $1) < 0.01 }, "\(colour)")
        }
    }

    @Test func standardKeepsBlackAndWhiteAndGreysNeutral() throws {
        let table = try #require(LookTables.shared.table(for: .standard))
        let black = try render(0, 0, 0, through: table), white = try render(1, 1, 1, through: table)
        #expect(black.allSatisfy { $0 < 0.01 })
        #expect(white.allSatisfy { $0 > 0.99 })
        let grey = try render(0.5, 0.5, 0.5, through: table)
        #expect(abs(grey[0] - grey[1]) < 0.02 && abs(grey[1] - grey[2]) < 0.03)
    }

    @Test func theLooksLeaveMidGreyWhereItWas() throws {
        for look in Look.builtIn.filter({ $0 != .neutral }) {
            let table = try #require(LookTables.shared.table(for: look))
            let out = try render(0.5, 0.5, 0.5, through: table)
            #expect(out.allSatisfy { abs($0 - 0.5) < 0.03 }, "\(look.name)")
        }
    }

    @Test func standardCalmsSaturation() throws {
        let table = try #require(LookTables.shared.table(for: .standard))
        let out = try render(0.8, 0.3, 0.3, through: table)
        #expect(out[0] - out[1] < 0.8 - 0.3)
    }

    @Test func monoMakesColoursGrey() throws {
        let table = try #require(LookTables.shared.table(for: .mono))
        let out = try render(0.9, 0.2, 0.1, through: table)
        #expect(abs(out[0] - out[1]) < 0.02 && abs(out[1] - out[2]) < 0.02)
    }

    @Test func aLookIsNamedInTheDevelopedFilesMetadata() throws {
        let looked = ReviewImageRenderer.developedProperties(from: Data(), width: 10, height: 10, look: .muted)
        let plain = ReviewImageRenderer.developedProperties(from: Data(), width: 10, height: 10)
        let comment = (looked[kCGImagePropertyExifDictionary] as? [CFString: Any])?[kCGImagePropertyExifUserComment]
        #expect(Look.fromComment(comment as? String) == .muted)
        let plainExif = plain[kCGImagePropertyExifDictionary] as? [CFString: Any]
        #expect(plainExif?[kCGImagePropertyExifUserComment] == nil)
    }

    @Test func aDevelopedPhotoNamesEveryLookIncludingNeutral() {
        let properties = ReviewImageRenderer.developedProperties(from: Data(), width: 10, height: 10, look: .neutral)
        let comment = (properties[kCGImagePropertyExifDictionary] as? [CFString: Any])?[kCGImagePropertyExifUserComment]
        #expect(Look.fromComment(comment as? String) == .neutral)
    }

    @Test func aCommentGivesABuiltInLookOrAnImportedOneKnownOnlyByItsName() throws {
        for look in Look.builtIn { #expect(Look.fromComment(look.comment) == look) }
        let imported = try #require(Look.fromComment("Glint look: My Grade"))
        #expect(imported.name == "My Grade" && imported.kind == .imported)
        #expect(Look.fromComment("Glint look: ") == nil)
        #expect(Look.fromComment("shot on a beach") == nil)
        #expect(Look.fromComment(nil) == nil)
    }

    @Test func aSavedInfoRemembersTheLook() {
        let info = PhotoInfo(metadata: [:], format: .heic, whiteBalance: .auto, fileBytes: 0)
        #expect(info.saved(pixelWidth: 1, pixelHeight: 1, fileBytes: 1, look: .muted).look == .muted)
        #expect(info.saved(pixelWidth: 1, pixelHeight: 1, fileBytes: 1, look: .neutral).look == .neutral)
        #expect(info.look == nil)
    }

    @Test func aPhotoFoundInTheLibraryTellsItsLookFromItsMetadata() {
        let exif: [String: Any] = [kCGImagePropertyExifUserComment as String: Look.mono.comment]
        let info = PhotoInfo(
            metadata: [kCGImagePropertyExifDictionary as String: exif], format: .heic, whiteBalance: nil, fileBytes: 0)
        #expect(info.look == .mono)
        let plain = PhotoInfo(metadata: [:], format: .heic, whiteBalance: nil, fileBytes: 0)
        #expect(plain.look == nil)
    }
}

@Suite("Looks model")
@MainActor
struct LooksModelTests {
    @Test func aNewInstallStartsOnStandard() {
        #expect(LooksModel().selected == .standard)
    }

    @Test func settingsSavedBeforeLooksExistedKeepTheNeutralDevelop() {
        let model = LooksModel()
        model.restore(SavedSettings())
        #expect(model.selected == .neutral)
    }

    @Test func aSavedLookComesBackAndAnUnknownOneBecomesNeutral() {
        let model = LooksModel()
        var saved = SavedSettings()
        saved.look = "mono"
        model.restore(saved)
        #expect(model.selected == .mono)
        saved.look = "from-a-newer-glint"
        model.restore(saved)
        #expect(model.selected == .neutral)
    }

    @Test func choosingALookChangesIt() {
        let model = LooksModel()
        model.select(.muted)
        #expect(model.selected == .muted)
    }
}
