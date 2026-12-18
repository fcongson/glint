import Observation

/// Which look developed HEICs get. Saved with the other settings (`SavedSettings.look`).
@MainActor
@Observable
final class LooksModel {
    private(set) var selected = Look.newInstall

    func select(_ look: Look) { selected = look }

    /// Settings saved before looks existed have no look and keep the plain develop they were made with; so does one
    /// naming a look this version doesn't know.
    func restore(_ saved: SavedSettings) {
        selected = Look.withID(saved.look) ?? .neutral
    }
}
