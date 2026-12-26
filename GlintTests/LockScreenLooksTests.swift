import Foundation
import Testing

@testable import Glint

/// Choosing imported looks for the Lock Screen, and what its camera ends up with.
@Suite("Lock Screen looks")
@MainActor
struct LockScreenLooksTests {
    @MainActor final class Published {
        var latest = LockScreenLooks(entries: [])
    }

    private func store() -> LookStore {
        LookStore(
            directory: FileManager.default.temporaryDirectory.appendingPathComponent(
                "lockscreen-\(UUID().uuidString)", isDirectory: true))
    }

    private func add(_ name: String, to library: LookLibrary) throws -> Look {
        let draft = try LookImporter.prepare(Data(CubeParserTests.identityText(size: 2).utf8), fileName: "a.cube")
        return try library.importLook(draft, name: name, inputSpace: .srgb)
    }

    @Test func threeCanBeChosenAndAFourthIsRefused() throws {
        let library = LookLibrary(store: store(), entitlement: .unlocked)
        let looks = try ["a", "b", "c", "d"].map { try add($0, to: library) }
        for look in looks { library.setOnLockScreen(look, true) }
        #expect(library.catalog.lockScreenLooks == Array(looks.prefix(3)))
        library.setOnLockScreen(.standard, true)  // Glint's own are there anyway
        library.delete(looks[0])
        library.setOnLockScreen(looks[3], true)
        #expect(library.catalog.lockScreenLooks == Array(looks.suffix(3)))
    }

    @Test func theChoiceIsPublishedAndUnpacksIntoTheLockScreensLibrary() async throws {
        let store = store(), published = Published()
        let library = LookLibrary(store: store, entitlement: .unlocked) { published.latest = $0 }
        let chosen = try add("Warm", to: library)
        _ = try add("Cool", to: library)
        library.setOnLockScreen(chosen, true)
        await library.finishPublishing()
        #expect(published.latest.entries.map(\.name) == ["Warm"])
        let drift = try #require(library.lockScreenDrift[chosen.id])
        #expect(LockScreenLooks.match(drift: drift) == "close match")

        let lockStore = self.store()
        try published.latest.install(into: lockStore)
        let lockLibrary = LookLibrary(store: lockStore, entitlement: .unlocked)
        #expect(lockLibrary.shown() == Look.builtIn + [chosen])
        #expect(lockStore.table(id: chosen.id) != nil)
        #expect(LookLibrary(store: store, entitlement: .unlocked).catalog.lockScreenIDs == [chosen.id])
    }

    @Test func aLookThatDidntCrossShowsAsNeutralAndStaysTheChoice() {
        let model = LooksModel()
        var saved = SavedSettings()
        saved.look = UUID().uuidString
        model.restore(saved)
        #expect(model.selected == .neutral)
        #expect(model.preferredID == saved.look)
    }
}
