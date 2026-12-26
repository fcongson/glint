import Foundation
import Observation
import os

/// The looks a person has, kept and saved. It holds a `LookCatalog` (the rules) and a `LookStore` (the files), and the
/// entitlement that decides whether imported looks can be used. Without a store, as in tests and previews, there are
/// only Glint's own looks and nothing can be imported.
@MainActor
@Observable
final class LookLibrary {
    private(set) var catalog: LookCatalog
    var entitlement: LookEntitlement
    /// How close each Lock Screen copy is to its look (`PackedLook.drift`), once packed.
    private(set) var lockScreenDrift: [String: Double] = [:]

    private let store: LookStore?
    /// Where the chosen looks are handed to the Lock Screen camera. Does nothing unless the library is the app's.
    private let publish: @MainActor (LockScreenLooks) -> Void
    @ObservationIgnored private var publishing: Task<Void, Never>?

    init(
        store: LookStore? = nil, entitlement: LookEntitlement = .initial,
        publish: @escaping @MainActor (LockScreenLooks) -> Void = { _ in }
    ) {
        self.store = store
        self.entitlement = entitlement
        self.publish = publish
        catalog = store?.loadCatalog() ?? LookCatalog()
        publishLockScreenLooks()
    }

    /// The library on disk, handing its Lock Screen choices to the other copy of Glint.
    static func onDisk() -> LookLibrary {
        #if LOCKED_CAPTURE
            LookLibrary(store: .shared)
        #else
            LookLibrary(store: .shared) { looks in
                looks.save(to: SharedDefaults.store)
                Task { await SettingsHandoff.shared.push() }
            }
        #endif
    }

    var canImport: Bool { store != nil && entitlement == .unlocked && catalog.canAddImport }

    func look(withID id: String?) -> Look? { catalog.look(withID: id) }
    func isUsable(_ look: Look) -> Bool { LookCatalog.isUsable(look, entitlement) }
    func shown(keeping current: Look? = nil) -> [Look] { catalog.shown(entitlement, keeping: current) }
    func next(after look: Look) -> Look { catalog.next(after: look, entitlement) }

    /// Saves the draft's table and adds it to the end of the list, under `name` made unique.
    func importLook(_ draft: LookDraft, name: String, inputSpace: InputSpace) throws -> Look {
        guard let store, entitlement == .unlocked else { throw LookImportError.notAvailable }
        guard catalog.canAddImport else { throw LookImportError.full }
        let look = Look.imported(id: UUID().uuidString, name: catalog.uniqueName(name), inputSpace: inputSpace)
        var next = catalog
        _ = next.add(look)
        do {
            try store.write(draft.table, id: look.id)
            try store.save(next)
        } catch {
            store.remove(id: look.id)
            Logger(subsystem: "Glint", category: "looks")
                .error("An imported look couldn't be saved: \(String(describing: error), privacy: .public)")
            throw LookImportError.couldNotSave
        }
        catalog = next
        return look
    }

    func rename(_ look: Look, to name: String) { change { $0.rename(look.id, to: name) } }
    func setInputSpace(_ look: Look, _ space: InputSpace) { change { $0.setInputSpace(look.id, space) } }
    func move(_ look: Look, to index: Int) { change { $0.move(look.id, to: index) } }
    func setHidden(_ look: Look, _ hidden: Bool) { change { $0.setHidden(look.id, hidden) } }

    func setOnLockScreen(_ look: Look, _ isOn: Bool) { change { $0.setOnLockScreen(look.id, isOn) } }

    /// Returns once the latest choice has been packed and handed over.
    func finishPublishing() async { await publishing?.value }

    /// Packing takes a moment, so it's done off the main actor, one choice after another.
    private func publishLockScreenLooks() {
        guard let store else { return }
        let looks = entitlement == .unlocked ? catalog.lockScreenLooks : []
        let previous = publishing
        publishing = Task { [weak self, publish] in
            await previous?.value
            let packed = await Task.detached(priority: .utility) {
                LockScreenLooks.packing(looks) { store.table(id: $0.id) }
            }.value
            self?.lockScreenDrift = packed.drift
            publish(packed)
        }
    }

    func delete(_ look: Look) {
        guard look.kind == .imported else { return }
        change { $0.delete(look.id) }
        store?.remove(id: look.id)
        LookTables.shared.forget(look.id)
    }

    private func change(_ edit: (inout LookCatalog) -> Void) {
        var next = catalog
        edit(&next)
        guard next != catalog else { return }
        let changesLockScreen = next.lockScreenLooks != catalog.lockScreenLooks
        catalog = next
        if changesLockScreen { publishLockScreenLooks() }
        do { try store?.save(next) } catch {
            Logger(subsystem: "Glint", category: "looks")
                .error("The looks couldn't be saved: \(String(describing: error), privacy: .public)")
        }
    }
}
