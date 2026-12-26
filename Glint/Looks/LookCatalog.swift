import Foundation

/// The looks a person has, in order: Glint's own and the ones they imported, which are hidden and which aren't. The
/// rules live here as a value so they can be tested without files or a screen; `LookLibrary` keeps one and saves it.
struct LookCatalog: Equatable, Sendable {
    static let maxImports = 20
    static let maxNameLength = 24
    /// How many imported looks the Lock Screen camera can carry and still match them closely (`LockScreenLooks`).
    static let maxOnLockScreen = 3

    private(set) var looks: [Look]
    private(set) var hiddenIDs: Set<String>
    private(set) var lockScreenIDs: [String]

    /// `order` and `hidden` are what was saved: ids it doesn't know are ignored, and a look it doesn't mention goes
    /// after the ones it does, so a new built-in look turns up at the end and nothing is lost.
    init(imported: [Look] = [], order: [String] = [], hidden: Set<String> = [], lockScreen: [String] = []) {
        var seen = Set<String>()
        let all = (Look.builtIn + imported.filter { $0.kind == .imported }).filter { seen.insert($0.id).inserted }
        let rank = Dictionary(order.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
        looks = all.enumerated()
            .sorted { (rank[$0.element.id] ?? Int.max, $0.offset) < (rank[$1.element.id] ?? Int.max, $1.offset) }
            .map(\.element)
        hiddenIDs = hidden.subtracting([Look.neutral.id]).intersection(seen)
        let importedIDs = Set(imported.map(\.id))
        lockScreenIDs = Array(lockScreen.filter(importedIDs.contains).prefix(Self.maxOnLockScreen))
    }

    var imports: [Look] { looks.filter { $0.kind == .imported } }
    /// The imports chosen for the Lock Screen, in the list's order.
    var lockScreenLooks: [Look] { looks.filter { lockScreenIDs.contains($0.id) } }
    var canAddToLockScreen: Bool { lockScreenIDs.count < Self.maxOnLockScreen }
    var canAddImport: Bool { imports.count < Self.maxImports }
    var order: [String] { looks.map(\.id) }

    func look(withID id: String?) -> Look? { looks.first { $0.id == id } }
    func isHidden(_ look: Look) -> Bool { hiddenIDs.contains(look.id) }

    static func isUsable(_ look: Look, _ entitlement: LookEntitlement) -> Bool {
        look.kind == .builtIn || entitlement == .unlocked
    }

    /// What the picker and the tool row offer: the looks that aren't hidden and can be used. `current` stays in the
    /// list even if hidden, so the picker always shows what is selected. Neutral is never hidden, so it is never empty.
    func shown(_ entitlement: LookEntitlement, keeping current: Look? = nil) -> [Look] {
        looks.filter { $0.id == current?.id || (!isHidden($0) && Self.isUsable($0, entitlement)) }
    }

    /// The look after `look` that the picker offers, going back to the start after the last. A look that isn't
    /// offered, because it was hidden or deleted, steps on from where it was.
    func next(after look: Look, _ entitlement: LookEntitlement) -> Look {
        let offered = Set(shown(entitlement).map(\.id))
        let start = looks.firstIndex { $0.id == look.id } ?? -1
        for step in 1...looks.count {
            let candidate = looks[(start + step) % looks.count]
            if offered.contains(candidate.id) { return candidate }
        }
        return .neutral
    }

    // MARK: Names

    /// A name that is safe to show and to write into a photo: control and invisible characters gone, runs of space
    /// made one, cut to `maxNameLength`.
    static func cleanName(_ raw: String) -> String {
        let visible = raw.map { $0.unicodeScalars.contains(where: isInvisible) ? " " : String($0) }.joined()
        let words = visible.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        let cut = String(words.prefix(maxNameLength)).trimmingCharacters(in: .whitespaces)
        return cut.isEmpty ? "Look" : cut
    }

    private static func isInvisible(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.properties.generalCategory {
        case .control, .format, .lineSeparator, .paragraphSeparator: true
        default: false
        }
    }

    /// `wanted`, cleaned, and numbered if another look has it. The built-ins count, since a photo names its look and
    /// two looks with one name couldn't be told apart when it is read back.
    func uniqueName(_ wanted: String, excluding id: String? = nil) -> String {
        let base = Self.cleanName(wanted)
        let taken = Set(looks.filter { $0.id != id }.map { $0.name.lowercased() })
        if !taken.contains(base.lowercased()) { return base }
        for number in 2... {
            let suffix = " \(number)"
            let candidate =
                String(base.prefix(Self.maxNameLength - suffix.count)).trimmingCharacters(in: .whitespaces) + suffix
            if !taken.contains(candidate.lowercased()) { return candidate }
        }
        return base
    }

    // MARK: Changes

    /// Adds an imported look at the end. False when there is no room, or the id is already here.
    mutating func add(_ look: Look) -> Bool {
        guard look.kind == .imported, canAddImport, self.look(withID: look.id) == nil else { return false }
        looks.append(look)
        return true
    }

    mutating func rename(_ id: String, to name: String) {
        guard let old = look(withID: id), old.kind == .imported else { return }
        replace(old, name: uniqueName(name, excluding: id), inputSpace: old.inputSpace)
    }

    mutating func setInputSpace(_ id: String, _ space: InputSpace) {
        guard let old = look(withID: id), old.kind == .imported else { return }
        replace(old, name: old.name, inputSpace: space)
    }

    private mutating func replace(_ old: Look, name: String, inputSpace: InputSpace) {
        guard let index = looks.firstIndex(of: old) else { return }
        looks[index] = .imported(id: old.id, name: name, inputSpace: inputSpace)
    }

    mutating func move(_ id: String, to index: Int) {
        guard let from = looks.firstIndex(where: { $0.id == id }) else { return }
        let look = looks.remove(at: from)
        looks.insert(look, at: min(max(index, 0), looks.count))
    }

    /// Neutral can't be hidden, so there is always something to choose.
    mutating func setHidden(_ id: String, _ hidden: Bool) {
        guard id != Look.neutral.id, look(withID: id) != nil else { return }
        if hidden { hiddenIDs.insert(id) } else { hiddenIDs.remove(id) }
    }

    /// Puts an imported look on the Lock Screen or takes it off. A fourth is refused rather than swapped in.
    mutating func setOnLockScreen(_ id: String, _ isOn: Bool) {
        guard look(withID: id)?.kind == .imported else { return }
        if !isOn {
            lockScreenIDs.removeAll { $0 == id }
        } else if !lockScreenIDs.contains(id), canAddToLockScreen {
            lockScreenIDs.append(id)
        }
    }

    /// Removes an imported look. False for a built-in, which stays.
    @discardableResult
    mutating func delete(_ id: String) -> Bool {
        guard let old = look(withID: id), old.kind == .imported else { return false }
        looks.removeAll { $0.id == id }
        hiddenIDs.remove(id)
        lockScreenIDs.removeAll { $0 == id }
        return true
    }
}
