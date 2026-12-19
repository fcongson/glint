import Foundation
import Testing

@testable import Glint

@Suite("Look store")
struct LookStoreTests {
    private func folder() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("looks-\(UUID().uuidString)", isDirectory: true)
    }

    private func table(size: Int = 2) throws -> LookTable {
        try CubeParser.parse(CubeParserTests.identityText(size: size, header: "TITLE \"Mine\""))
    }

    private func look(_ name: String, in space: InputSpace = .srgb) -> Look {
        .imported(id: UUID().uuidString, name: name, inputSpace: space)
    }

    @Test func nothingSavedGivesGlintsOwnLooks() {
        #expect(LookStore(directory: folder()).loadCatalog() == LookCatalog())
    }

    @Test func aCatalogAndItsTablesComeBackAsTheyWereSaved() throws {
        let store = LookStore(directory: folder())
        let warm = look("Warm", in: .glintNeutral), cool = look("Cool")
        var catalog = LookCatalog(imported: [warm, cool])
        catalog.setHidden("muted", true)
        catalog.move(cool.id, to: 0)
        try store.write(try table(), id: warm.id)
        try store.write(try table(size: 3), id: cool.id)
        try store.save(catalog)
        #expect(store.loadCatalog() == catalog)
        #expect(store.table(id: cool.id)?.cubeSize == 3)
        #expect(store.table(id: warm.id)?.title == "Mine")
    }

    @Test func aCurveAndADomainSurviveTheRoundTrip() throws {
        let store = LookStore(directory: folder())
        let id = UUID().uuidString
        let curve = try CubeParser.parse(
            "DOMAIN_MIN -1\nDOMAIN_MAX 2\nLUT_1D_SIZE 2\n0 0 0\n1 1 1".replacingOccurrences(
                of: "DOMAIN_MIN -1", with: "DOMAIN_MIN -1 -1 -1"
            ).replacingOccurrences(of: "DOMAIN_MAX 2", with: "DOMAIN_MAX 2 2 2"))
        try store.write(curve, id: id)
        #expect(store.table(id: id) == curve)
    }

    @Test func anImportWhoseTableIsMissingDropsOutAndTheRestStay() throws {
        let store = LookStore(directory: folder())
        let kept = look("Kept"), lost = look("Lost")
        try store.write(try table(), id: kept.id)
        try store.save(LookCatalog(imported: [kept, lost]))
        let loaded = store.loadCatalog()
        #expect(loaded.look(withID: kept.id) != nil)
        #expect(loaded.look(withID: lost.id) == nil)
    }

    @Test func aDamagedManifestOrTableIsLeftOutNotACrash() throws {
        let directory = folder()
        let store = LookStore(directory: directory)
        let mine = look("Mine")
        try store.write(try table(), id: mine.id)
        try store.save(LookCatalog(imported: [mine]))
        try Data("not json".utf8).write(to: directory.appendingPathComponent("looks.json"))
        #expect(store.loadCatalog() == LookCatalog())
        try store.save(LookCatalog(imported: [mine]))
        try Data("garbage".utf8).write(to: directory.appendingPathComponent("\(mine.id).looktable"))
        #expect(store.table(id: mine.id) == nil)
        #expect(store.loadCatalog().look(withID: mine.id) == nil)
    }

    @Test func aTableWhoseNumbersDontMatchItsSizeIsNotUsed() throws {
        let store = LookStore(directory: folder())
        let id = UUID().uuidString
        let bad = LookTable(title: nil, domain: 0...1, body: .cube(size: 33, data: Data(count: 16)))
        #expect(!bad.isConsistent)
        try store.write(bad, id: id)
        #expect(store.table(id: id) == nil)
    }

    @Test func aManifestFromANewerVersionIsNotRead() throws {
        let directory = folder()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let json = #"{"version":99,"order":[],"hidden":[],"imports":[]}"#
        try Data(json.utf8).write(to: directory.appendingPathComponent("looks.json"))
        #expect(LookStore(directory: directory).loadCatalog() == LookCatalog())
    }

    @Test func onlyIDsMadeByUUIDReachTheDisk() throws {
        let store = LookStore(directory: folder())
        #expect(throws: LookStoreError.self) { try store.write(try table(), id: "../escape") }
        #expect(store.table(id: "../escape") == nil)
        #expect(!LookStore.isValid(id: ""))
        #expect(LookStore.isValid(id: UUID().uuidString))
    }

    @Test func removingATableDeletesItsFile() throws {
        let store = LookStore(directory: folder())
        let id = UUID().uuidString
        try store.write(try table(), id: id)
        store.remove(id: id)
        #expect(store.table(id: id) == nil)
        store.remove(id: "../escape")
    }
}
