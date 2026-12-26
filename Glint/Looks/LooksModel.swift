import Observation

/// The looks on offer and which one is chosen, for the picker and the tool row.
struct LookSelection: Equatable {
    let selected: Look
    let choices: [Look]
}

/// Which look developed HEICs get. The choice is saved with the other settings (`SavedSettings.look`) as an id, and
/// is kept even while it can't be used: a locked import falls back to Neutral for now and comes back when unlocked.
@MainActor
@Observable
final class LooksModel {
    let library: LookLibrary
    private(set) var preferredID = Look.newInstall.id

    init(library: LookLibrary = LookLibrary()) {
        self.library = library
    }

    /// The look in use: the one chosen if it still exists and can be used, else Neutral.
    var selected: Look {
        guard let look = library.look(withID: preferredID), library.isUsable(look) else { return .neutral }
        return look
    }

    var selection: LookSelection { LookSelection(selected: selected, choices: library.shown(keeping: selected)) }
    var next: Look { library.next(after: selected) }

    func select(_ look: Look) {
        guard library.isUsable(look) else { return }
        preferredID = look.id
    }

    func delete(_ look: Look) {
        library.delete(look)
        if preferredID == look.id { preferredID = Look.neutral.id }
    }

    /// Settings saved before looks existed have no look and keep the plain develop they were made with. A look that
    /// isn't here is kept, showing as Neutral: the Lock Screen camera has only some of the app's, and mustn't hand
    /// Neutral back as the choice.
    func restore(_ saved: SavedSettings) {
        preferredID = saved.look ?? Look.neutral.id
    }
}
