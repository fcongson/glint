import Foundation
import os

private struct StoredLook: Codable {
    let id: String
    let name: String
    let inputSpace: InputSpace
}

private struct StoredLooks: Codable {
    var version: Int
    var order: [String]
    var hidden: [String]
    var imports: [StoredLook]
    var lockScreen: [String]?  // saved before looks could be chosen for the Lock Screen, there are none
}

private struct StoredTable: Codable {
    var version: Int
    var table: LookTable
}

enum LookStoreError: Error { case invalidID }

/// Keeps the imported looks in a folder: `looks.json` for what the catalog holds, and a file per imported table
/// holding the numbers already parsed, so using a look is a read and not a parse.
/// Table files are only ever added or removed, never rewritten.
struct LookStore: Sendable {
    static let version = 1

    let directory: URL

    /// The app's looks are in the app group. The Lock Screen camera has its own, unpacked from what the app handed
    /// over (`LockScreenLooks`).
    static let shared: LookStore? = {
        #if LOCKED_CAPTURE
            let parent: URL? = FileManager.default.temporaryDirectory
        #else
            let parent = FileManager.default.containerURL(
                forSecurityApplicationGroupIdentifier: SharedDefaults.groupID)
        #endif
        return parent.map { LookStore(directory: $0.appendingPathComponent("Looks", isDirectory: true)) }
    }()

    private var manifestURL: URL { directory.appendingPathComponent("looks.json") }
    private func tableURL(_ id: String) -> URL { directory.appendingPathComponent(id + ".looktable") }

    /// Ids are made by `UUID`, which keeps a table's file name from reaching outside the folder.
    static func isValid(id: String) -> Bool { UUID(uuidString: id) != nil }

    private static let writing: Data.WritingOptions = [.atomic, .completeFileProtectionUntilFirstUserAuthentication]
    private static let log = Logger(subsystem: "Glint", category: "looks")

    /// What was saved. A missing or unreadable file gives just Glint's own looks; an import whose table is gone drops
    /// out (logged), and the rest are kept.
    func loadCatalog() -> LookCatalog {
        guard let data = try? Data(contentsOf: manifestURL) else { return LookCatalog() }
        guard let stored = try? JSONDecoder().decode(StoredLooks.self, from: data), stored.version == Self.version
        else {
            Self.log.error("looks.json couldn't be read, so only Glint's own looks are offered")
            return LookCatalog()
        }
        let imports = stored.imports.compactMap { record -> Look? in
            guard Self.isValid(id: record.id), table(id: record.id) != nil else {
                Self.log.error("An imported look's table is missing or unreadable, so it is left out")
                return nil
            }
            return .imported(id: record.id, name: LookCatalog.cleanName(record.name), inputSpace: record.inputSpace)
        }
        return LookCatalog(
            imported: imports, order: stored.order, hidden: Set(stored.hidden), lockScreen: stored.lockScreen ?? [])
    }

    func save(_ catalog: LookCatalog) throws {
        let stored = StoredLooks(
            version: Self.version, order: catalog.order, hidden: catalog.hiddenIDs.sorted(),
            imports: catalog.imports.map { StoredLook(id: $0.id, name: $0.name, inputSpace: $0.inputSpace) },
            lockScreen: catalog.lockScreenIDs)
        try createDirectory()
        try JSONEncoder().encode(stored).write(to: manifestURL, options: Self.writing)
    }

    func write(_ table: LookTable, id: String) throws {
        guard Self.isValid(id: id) else { throw LookStoreError.invalidID }
        try createDirectory()
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        try encoder.encode(StoredTable(version: Self.version, table: table)).write(
            to: tableURL(id), options: Self.writing)
    }

    /// The table saved for `id`; nil if it is missing, unreadable, or its numbers don't add up to its size.
    func table(id: String) -> LookTable? {
        guard Self.isValid(id: id), let data = try? Data(contentsOf: tableURL(id)),
            let stored = try? PropertyListDecoder().decode(StoredTable.self, from: data),
            stored.version == Self.version, stored.table.isConsistent
        else { return nil }
        return stored.table
    }

    func remove(id: String) {
        guard Self.isValid(id: id) else { return }
        try? FileManager.default.removeItem(at: tableURL(id))
    }

    private func createDirectory() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }
}
