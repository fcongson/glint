import Testing

@testable import Glint

@Suite("Look catalog")
struct LookCatalogTests {
    private func imported(_ name: String, id: String? = nil) -> Look {
        .imported(id: id ?? "id-\(name)", name: name, inputSpace: .srgb)
    }

    private func catalog(_ names: String...) -> LookCatalog {
        LookCatalog(imported: names.map { imported($0) })
    }

    @Test func startsWithGlintsLooksInOrder() {
        #expect(LookCatalog().looks == Look.builtIn)
        #expect(LookCatalog().look(withID: "muted") == .muted)
        #expect(LookCatalog().look(withID: "kodak") == nil)
        #expect(LookCatalog().look(withID: nil) == nil)
    }

    @Test func savedOrderAndHiddenAreKeptAndUnknownIDsIgnored() {
        let mine = imported("Mine")
        let saved = LookCatalog(
            imported: [mine], order: ["mono", "gone", mine.id, "neutral"], hidden: ["muted", "gone", "neutral"])
        #expect(saved.order == ["mono", mine.id, "neutral", "standard", "muted"])
        #expect(saved.hiddenIDs == ["muted"])
    }

    @Test func aDuplicateIDAndABuiltInPassedAsImportedAreDropped() {
        let one = imported("One", id: "same")
        let catalog = LookCatalog(imported: [one, imported("Two", id: "same"), .standard])
        #expect(catalog.looks.count == Look.builtIn.count + 1)
    }

    @Test func hidingTakesALookOutOfWhatIsShownAndNeutralCannotBeHidden() {
        var catalog = catalog("Mine")
        catalog.setHidden("muted", true)
        catalog.setHidden("neutral", true)
        #expect(catalog.shown(.unlocked).map(\.id) == ["neutral", "standard", "mono", "id-Mine"])
        catalog.setHidden("muted", false)
        #expect(catalog.shown(.unlocked).contains(.muted))
    }

    @Test func theSelectedLookStaysShownEvenIfHidden() {
        var catalog = LookCatalog()
        catalog.setHidden("muted", true)
        #expect(catalog.shown(.unlocked, keeping: .muted).contains(.muted))
    }

    @Test func lockedImportsAreNotOfferedAndBuiltInsAlwaysAre() {
        let catalog = catalog("Mine")
        #expect(catalog.shown(.locked) == Look.builtIn)
        #expect(catalog.shown(.unlocked).count == Look.builtIn.count + 1)
        #expect(LookCatalog.isUsable(.mono, .locked))
        #expect(!LookCatalog.isUsable(imported("Mine"), .locked))
    }

    @Test func nextStepsThroughWhatIsOfferedAndWrapsAround() {
        var catalog = catalog("Mine")
        #expect(catalog.next(after: .neutral, .unlocked) == .standard)
        #expect(catalog.next(after: .mono, .unlocked).name == "Mine")
        #expect(catalog.next(after: imported("Mine"), .unlocked) == .neutral)
        catalog.setHidden("standard", true)
        #expect(catalog.next(after: .neutral, .unlocked) == .muted)
        #expect(catalog.next(after: .mono, .locked) == .neutral)
    }

    @Test func nextFromALookThatWasHiddenOrDeletedSteppsOnFromWhereItWas() {
        var catalog = catalog("Mine")
        catalog.setHidden("standard", true)
        #expect(catalog.next(after: .standard, .unlocked) == .muted)
        #expect(catalog.next(after: imported("Deleted"), .unlocked) == .neutral)
    }

    @Test func cleaningANameRemovesControlAndInvisibleCharactersAndCutsItShort() {
        #expect(LookCatalog.cleanName("  Warm\n\tfilm\u{0}  ") == "Warm film")
        #expect(LookCatalog.cleanName("a\u{202E}b\u{200B}c") == "a b c")
        #expect(LookCatalog.cleanName("") == "Look")
        #expect(LookCatalog.cleanName(" \n ") == "Look")
        #expect(LookCatalog.cleanName(String(repeating: "x", count: 100)).count == LookCatalog.maxNameLength)
        #expect(LookCatalog.cleanName("Fujifilm \u{1F4F7}") == "Fujifilm \u{1F4F7}")
    }

    @Test func aTakenNameGetsANumberBuiltInsAndCaseIncluded() {
        let catalog = catalog("Warm", "Warm 2")
        #expect(catalog.uniqueName("Cool") == "Cool")
        #expect(catalog.uniqueName("warm") == "warm 3")
        #expect(catalog.uniqueName("Standard") == "Standard 2")
        #expect(catalog.uniqueName("Warm", excluding: "id-Warm") == "Warm")
        let long = String(repeating: "y", count: 40)
        let twice = LookCatalog(imported: [imported(LookCatalog.cleanName(long))]).uniqueName(long)
        #expect(twice.count <= LookCatalog.maxNameLength && twice.hasSuffix(" 2"))
    }

    @Test func renamingChangesAnImportOnlyAndKeepsNamesUnique() {
        var catalog = catalog("Warm", "Cool")
        catalog.rename("id-Cool", to: "Warm")
        #expect(catalog.look(withID: "id-Cool")?.name == "Warm 2")
        catalog.rename("muted", to: "Mine")
        #expect(catalog.look(withID: "muted") == .muted)
        let before = catalog
        catalog.rename("nope", to: "x")
        #expect(catalog == before)
    }

    @Test func theInputSpaceOfAnImportCanChange() {
        var catalog = catalog("Warm")
        catalog.setInputSpace("id-Warm", .glintNeutral)
        #expect(catalog.look(withID: "id-Warm")?.inputSpace == .glintNeutral)
        catalog.setInputSpace("standard", .srgb)
        #expect(catalog.look(withID: "standard") == .standard)
    }

    @Test func aLookCanBeMovedAnywhereAndTheIndexIsClamped() {
        var catalog = catalog("Warm")
        catalog.move("mono", to: 0)
        #expect(catalog.order.first == "mono")
        catalog.move("mono", to: 99)
        #expect(catalog.order.last == "mono")
        catalog.move("mono", to: -5)
        #expect(catalog.order.first == "mono")
        #expect(catalog.looks.count == Look.builtIn.count + 1)
    }

    @Test func onlyAnImportCanBeDeletedAndItsHiddenFlagGoesWithIt() {
        var catalog = catalog("Warm")
        catalog.setHidden("id-Warm", true)
        let builtIn = catalog.delete("muted")
        let removed = catalog.delete("id-Warm")
        let again = catalog.delete("id-Warm")
        #expect(!builtIn && removed && !again)
        #expect(catalog.look(withID: "id-Warm") == nil && catalog.hiddenIDs.isEmpty)
    }

    @Test func thereIsRoomForTwentyImports() {
        var catalog = LookCatalog()
        for number in 0..<LookCatalog.maxImports {
            let added = catalog.add(imported("L\(number)"))
            #expect(added)
        }
        #expect(!catalog.canAddImport)
        let overflow = catalog.add(imported("One more"))
        #expect(!overflow)
        catalog.delete("id-L0")
        let room = catalog.add(imported("One more"))
        #expect(room)
    }

    @Test func aBuiltInOrADuplicateCannotBeAdded() {
        var catalog = catalog("Warm")
        let builtIn = catalog.add(.muted)
        let duplicate = catalog.add(imported("Other", id: "id-Warm"))
        #expect(!builtIn && !duplicate)
    }
}
