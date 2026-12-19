import Foundation
import Testing

@testable import Glint

@Suite("Look library")
@MainActor
struct LookLibraryTests {
    private func store() -> LookStore {
        LookStore(
            directory: FileManager.default.temporaryDirectory.appendingPathComponent(
                "library-\(UUID().uuidString)", isDirectory: true))
    }

    private func draft(_ name: String = "Warm") throws -> LookDraft {
        try LookImporter.prepare(Data(CubeParserTests.identityText(size: 2).utf8), fileName: "\(name).cube")
    }

    @Test func withoutAStoreThereAreOnlyGlintsLooksAndNothingToImportInto() {
        let library = LookLibrary(entitlement: .unlocked)
        #expect(library.shown() == Look.builtIn)
        #expect(!library.canImport)
        #expect(throws: LookImportError.notAvailable) {
            try library.importLook(try draft(), name: "x", inputSpace: .srgb)
        }
    }

    @Test func anImportIsSavedAndComesBackInANewLibrary() throws {
        let store = store()
        let library = LookLibrary(store: store, entitlement: .unlocked)
        let look = try library.importLook(try draft(), name: "Warm", inputSpace: .srgb)
        #expect(library.shown().last == look)
        #expect(store.table(id: look.id) != nil)
        let reopened = LookLibrary(store: store, entitlement: .unlocked)
        #expect(reopened.look(withID: look.id) == look)
    }

    @Test func aNameAlreadyInUseIsNumbered() throws {
        let library = LookLibrary(store: store(), entitlement: .unlocked)
        _ = try library.importLook(try draft(), name: "Warm", inputSpace: .srgb)
        #expect(try library.importLook(try draft(), name: "Warm", inputSpace: .srgb).name == "Warm 2")
        #expect(try library.importLook(try draft(), name: "Standard", inputSpace: .srgb).name == "Standard 2")
    }

    @Test func lockedMeansNoImportingAndImportsAreNotOffered() throws {
        let store = store()
        let unlocked = LookLibrary(store: store, entitlement: .unlocked)
        let look = try unlocked.importLook(try draft(), name: "Warm", inputSpace: .srgb)
        let locked = LookLibrary(store: store, entitlement: .locked)
        #expect(locked.look(withID: look.id) == look)
        #expect(!locked.isUsable(look) && !locked.canImport)
        #expect(locked.shown() == Look.builtIn)
        #expect(throws: LookImportError.notAvailable) {
            try locked.importLook(try draft(), name: "x", inputSpace: .srgb)
        }
    }

    @Test func theLimitStopsImporting() throws {
        let library = LookLibrary(store: store(), entitlement: .unlocked)
        for number in 0..<LookCatalog.maxImports {
            _ = try library.importLook(try draft(), name: "Look \(number)", inputSpace: .srgb)
        }
        #expect(!library.canImport)
        #expect(throws: LookImportError.full) { try library.importLook(try draft(), name: "More", inputSpace: .srgb) }
    }

    @Test func renamingHidingMovingAndInputSpaceAreSaved() throws {
        let store = store()
        let library = LookLibrary(store: store, entitlement: .unlocked)
        let look = try library.importLook(try draft(), name: "Warm", inputSpace: .srgb)
        library.rename(look, to: "Cool")
        library.setInputSpace(look, .glintNeutral)
        library.setHidden(.muted, true)
        library.move(look, to: 0)
        let reopened = LookLibrary(store: store, entitlement: .unlocked).catalog
        #expect(reopened.look(withID: look.id)?.name == "Cool")
        #expect(reopened.look(withID: look.id)?.inputSpace == .glintNeutral)
        #expect(reopened.isHidden(.muted))
        #expect(reopened.order.first == look.id)
    }

    @Test func deletingAnImportRemovesItsFileAndABuiltInStays() throws {
        let store = store()
        let library = LookLibrary(store: store, entitlement: .unlocked)
        let look = try library.importLook(try draft(), name: "Warm", inputSpace: .srgb)
        library.delete(.muted)
        library.delete(look)
        #expect(library.look(withID: look.id) == nil && store.table(id: look.id) == nil)
        #expect(library.look(withID: "muted") == .muted)
    }

    @Test func aTableThatCantBeSavedLeavesNothingBehind() throws {
        let blocker = FileManager.default.temporaryDirectory.appendingPathComponent("blocker-\(UUID().uuidString)")
        try Data().write(to: blocker)
        let library = LookLibrary(store: LookStore(directory: blocker), entitlement: .unlocked)
        #expect(throws: LookImportError.couldNotSave) {
            try library.importLook(try draft(), name: "Warm", inputSpace: .srgb)
        }
        #expect(library.shown() == Look.builtIn)
    }
}

@Suite("Looks model with imports")
@MainActor
struct LooksModelImportTests {
    struct Rig {
        let model: LooksModel
        let library: LookLibrary
        let look: Look
    }

    private func model(_ entitlement: LookEntitlement = .unlocked) throws -> Rig {
        let store = LookStore(
            directory: FileManager.default.temporaryDirectory.appendingPathComponent(
                "model-\(UUID().uuidString)", isDirectory: true))
        let library = LookLibrary(store: store, entitlement: .unlocked)
        let draft = try LookImporter.prepare(Data(CubeParserTests.identityText(size: 2).utf8), fileName: "Warm.cube")
        let look = try library.importLook(draft, name: "Warm", inputSpace: .srgb)
        library.entitlement = entitlement
        return Rig(model: LooksModel(library: library), library: library, look: look)
    }

    @Test func anImportCanBeChosenAndSaved() throws {
        let rig = try model()
        let (model, look) = (rig.model, rig.look)
        model.select(look)
        #expect(model.selected == look && model.preferredID == look.id)
        #expect(model.selection.choices.contains(look))
    }

    @Test func aLockedImportFallsBackToNeutralAndComesBackWhenUnlocked() throws {
        let rig = try model()
        let (model, library, look) = (rig.model, rig.library, rig.look)
        model.select(look)
        library.entitlement = .locked
        #expect(model.selected == .neutral)
        #expect(model.preferredID == look.id)
        library.entitlement = .unlocked
        #expect(model.selected == look)
    }

    @Test func aLockedImportCantBeChosen() throws {
        let rig = try model(.locked)
        let (model, look) = (rig.model, rig.look)
        model.select(look)
        #expect(model.selected == .standard)
    }

    @Test func aSavedImportRestoresAndADeletedOneBecomesNeutral() throws {
        let rig = try model()
        let (model, look) = (rig.model, rig.look)
        var saved = SavedSettings()
        saved.look = look.id
        model.restore(saved)
        #expect(model.selected == look)
        model.delete(look)
        #expect(model.selected == .neutral && model.preferredID == Look.neutral.id)
        model.restore(saved)
        #expect(model.selected == .neutral)
    }

    @Test func aLockedSavedImportKeepsItsChoiceThroughARestore() throws {
        let rig = try model()
        let (model, library, look) = (rig.model, rig.library, rig.look)
        library.entitlement = .locked
        var saved = SavedSettings()
        saved.look = look.id
        model.restore(saved)
        #expect(model.selected == .neutral && model.preferredID == look.id)
    }

    @Test func theChipStepsToTheNextLookYouCanUse() throws {
        let rig = try model()
        let (model, library, look) = (rig.model, rig.library, rig.look)
        model.select(.mono)
        #expect(model.next == look)
        library.entitlement = .locked
        #expect(model.next == .neutral)
    }

    @Test func aHiddenLookIsLeftOutOfTheChoicesUnlessItIsSelected() throws {
        let rig = try model()
        let (model, library) = (rig.model, rig.library)
        library.setHidden(.muted, true)
        #expect(!model.selection.choices.contains(.muted))
        model.select(.muted)
        #expect(model.selection.choices.contains(.muted))
    }
}
