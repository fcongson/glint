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

    private let store: LookStore?

    init(store: LookStore? = nil, entitlement: LookEntitlement = .initial) {
        self.store = store
        self.entitlement = entitlement
        catalog = store?.loadCatalog() ?? LookCatalog()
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
        catalog = next
        do { try store?.save(next) } catch {
            Logger(subsystem: "Glint", category: "looks")
                .error("The looks couldn't be saved: \(String(describing: error), privacy: .public)")
        }
    }
}
