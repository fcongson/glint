import Foundation
import Testing

@testable import Glint

@Suite("Look importer")
struct LookImporterTests {
    private func prepare(_ text: String, file: String = "My Look.cube") throws -> LookDraft {
        try LookImporter.prepare(Data(text.utf8), fileName: file)
    }

    @Test func aGoodFileGivesADraftNamedAfterItsTitleOrItsFile() throws {
        let titled = try prepare(CubeParserTests.identityText(size: 2, header: "TITLE \"Warm Film\""))
        #expect(titled.name == "Warm Film" && titled.table.cubeSize == 2)
        let untitled = try prepare(CubeParserTests.identityText(size: 2), file: "Kodak 400.cube")
        #expect(untitled.name == "Kodak 400")
    }

    @Test func aDraftStartsOnSRGBBecauseThatIsWhatMostLUTsAreMadeFor() throws {
        #expect(try prepare(CubeParserTests.identityText(size: 2)).inputSpace == .srgb)
    }

    @Test func aFujifilmFLog2FileStartsOnFLog2() throws {
        let draft = try prepare(
            CubeParserTests.identityText(size: 2, header: "#Gamma:F-Log2 to PROVIA"), file: "FLog2_to_PROVIA.cube")
        #expect(draft.inputSpace == .fLog2)
    }

    @Test func aMessyNameIsCleaned() throws {
        let draft = try prepare(
            CubeParserTests.identityText(size: 2), file: "  a\u{202E}b\n\n\(String(repeating: "z", count: 60)).cube")
        #expect(draft.name.count <= LookCatalog.maxNameLength && !draft.name.contains("\u{202E}"))
    }

    @Test func aFileThatIsNotTextIsRefused() {
        #expect(throws: LookImportError.notText) {
            try LookImporter.prepare(Data([0xFF, 0xFE, 0x00, 0x80, 0xC3, 0x28]), fileName: "x.cube")
        }
    }

    @Test func aFileOverTheLimitIsRefusedBeforeItIsRead() {
        let big = Data(count: CubeParser.maxFileBytes + 1)
        #expect(throws: LookImportError.invalid(.tooLarge)) { try LookImporter.prepare(big, fileName: "x.cube") }
    }

    @Test func aBadFileIsRefusedWithTheParsersReason() {
        #expect(throws: LookImportError.invalid(.missingSize)) { try self.prepare("") }
        #expect(throws: LookImportError.invalid(.malformed(line: 2))) { try self.prepare("LUT_3D_SIZE 2\n0 0") }
    }

    private func file(_ contents: Data, name: String = "Warm.cube") throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent(name)
        try contents.write(to: url)
        return url
    }

    @Test func aFileIsReadFromItsURLAndNamedAfterIt() async throws {
        let url = try file(Data(CubeParserTests.identityText(size: 2).utf8))
        let draft = try await LookImporter.load(from: url)
        #expect(draft.name == "Warm" && draft.table.cubeSize == 2)
    }

    @Test func aMissingFileIsUnreadableAndABadOneKeepsItsReason() async throws {
        let missing = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).cube")
        await #expect(throws: LookImportError.unreadable) { try await LookImporter.load(from: missing) }
        let bad = try file(Data("LUT_3D_SIZE 2\n0 0".utf8))
        await #expect(throws: LookImportError.invalid(.malformed(line: 2))) { try await LookImporter.load(from: bad) }
    }

    @Test func aFileOverTheLimitIsRefusedBeforeItIsRead() async throws {
        let big = try file(Data(count: CubeParser.maxFileBytes + 1))
        await #expect(throws: LookImportError.invalid(.tooLarge)) { try await LookImporter.load(from: big) }
    }

    @Test func everyErrorHasAPlainMessage() {
        let errors: [LookImportError] = [
            .notText, .unreadable, .full, .notAvailable, .couldNotSave, .invalid(.tooLarge), .invalid(.missingSize),
            .invalid(.unsupported("input domains")), .invalid(.malformed(line: 3)),
            .invalid(.wrongEntryCount(expected: 8, found: 7)), .invalid(.notFinite),
        ]
        #expect(errors.allSatisfy { !$0.message.isEmpty && $0.message.hasSuffix(".") })
        #expect(LookImportError.invalid(.malformed(line: 3)).message.contains("3"))
    }
}
