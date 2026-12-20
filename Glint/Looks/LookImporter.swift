import Foundation

/// A `.cube` file read and checked, with the name and input space it will be offered under.
struct LookDraft: Sendable, Equatable {
    let table: LookTable
    let name: String
    let inputSpace: InputSpace
}

enum LookImportError: Error, Equatable {
    case notText
    case unreadable
    case invalid(CubeParseError)
    case full
    case notAvailable
    case couldNotSave

    /// What to tell the person, in plain words.
    var message: String {
        switch self {
        case .notText: "This doesn't look like a .cube file."
        case .unreadable: "Glint couldn't read that file."
        case .full: "You can import up to \(LookCatalog.maxImports) looks. Delete one to add another."
        case .notAvailable: "Importing looks needs the unlock."
        case .couldNotSave: "Glint couldn't save the look."
        case .invalid(let error): Self.message(for: error)
        }
    }

    private static func message(for error: CubeParseError) -> String {
        switch error {
        case .tooLarge: "The file, or the table it describes, is larger than Glint accepts."
        case .missingSize: "The file doesn't say how big its table is."
        case .unsupported(let what): "Glint can't use \(what)."
        case .malformed(let line): "Line \(line) isn't a valid entry."
        case .wrongEntryCount(let expected, let found): "The table should have \(expected) entries but has \(found)."
        case .notFinite: "The table has a value that isn't a number."
        }
    }
}

/// Turns a file the person chose into a draft. Pure and synchronous, so the caller runs it off the main actor.
enum LookImporter {
    static func prepare(_ data: Data, fileName: String) throws -> LookDraft {
        guard data.count <= CubeParser.maxFileBytes else { throw LookImportError.invalid(.tooLarge) }
        guard let text = String(data: data, encoding: .utf8) else { throw LookImportError.notText }
        let table: LookTable
        do { table = try CubeParser.parse(text) } catch let error as CubeParseError {
            throw LookImportError.invalid(error)
        }
        let stem = (fileName as NSString).deletingPathExtension
        return LookDraft(
            table: table, name: LookCatalog.cleanName(table.title ?? stem),
            inputSpace: InputSpace.guess(fromText: text, fileName: fileName))
    }

    /// Reads the file the picker returned, off the main actor, checking its size before reading any of it.
    @concurrent
    static func load(from url: URL) async throws -> LookDraft {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let data: Data
        do {
            let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
            guard size <= CubeParser.maxFileBytes else { throw LookImportError.invalid(.tooLarge) }
            data = try Data(contentsOf: url)
        } catch let error as LookImportError {
            throw error
        } catch {
            throw LookImportError.unreadable
        }
        return try prepare(data, fileName: url.lastPathComponent)
    }
}
