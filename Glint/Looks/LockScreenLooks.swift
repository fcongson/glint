import Foundation

/// The imported looks chosen for the Lock Screen camera, packed to cross in the settings handoff. The app makes this
/// from its library; the Lock Screen camera unpacks it into a library of its own.
struct LockScreenLooks: Codable, Equatable, Sendable {
    struct Entry: Codable, Equatable, Sendable {
        let id: String
        let name: String
        let inputSpace: InputSpace
        let table: Data
    }

    static let key = "lockScreenLooks"  // UserDefaults
    /// What the looks share of the system's 4 KB, after the settings and base64.
    static let byteBudget = 2000

    /// The most a copy may differ (`PackedLook.drift`) and still be called close.
    static let closeDrift = 3.0

    var entries: [Entry]
    /// How far each copy is from its original, by look id. For the app to show; it doesn't cross.
    var drift: [String: Double] = [:]

    private enum CodingKeys: String, CodingKey { case entries }

    /// In words, for the list of looks.
    static func match(drift: Double) -> String { drift <= closeDrift ? "close match" : "rough match" }

    /// `looks`, each with an equal share of the budget. One whose table is gone, or won't fit, is left out.
    static func packing(_ looks: [Look], table: (Look) -> LookTable?) -> LockScreenLooks {
        let share = byteBudget / max(looks.count, 1)
        var result = LockScreenLooks(entries: [])
        for look in looks {
            guard let table = table(look), let packed = PackedLook.pack(table, budget: share) else { continue }
            result.entries.append(Entry(id: look.id, name: look.name, inputSpace: look.inputSpace, table: packed))
            result.drift[look.id] = PackedLook.drift(of: packed, from: table, for: look.inputSpace)
        }
        return result
    }

    static func load(from defaults: UserDefaults) -> LockScreenLooks? {
        defaults.data(forKey: key).flatMap { try? PropertyListDecoder().decode(Self.self, from: $0) }
    }

    func save(to defaults: UserDefaults) {
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        guard let data = try? encoder.encode(self), data != defaults.data(forKey: Self.key) else { return }
        defaults.set(data, forKey: Self.key)
    }

    /// Writes these into `store`, beside Glint's own looks, as the Lock Screen camera's library.
    func install(into store: LookStore) throws {
        var looks = [Look]()
        for entry in entries {
            guard let table = PackedLook.unpack(entry.table) else { continue }
            try store.write(table, id: entry.id)
            looks.append(.imported(id: entry.id, name: entry.name, inputSpace: entry.inputSpace))
        }
        try store.save(LookCatalog(imported: looks))
    }
}
