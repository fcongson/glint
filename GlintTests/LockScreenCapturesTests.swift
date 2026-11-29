import Foundation
import Testing

@testable import Glint

@Suite("Lock Screen captures")
struct LockScreenCapturesTests {
    private func folder(_ name: String) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(
            "LockScreenCapturesTests-\(name)-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    /// What the Lock Screen session left is moved into Documents, not copied, so the session folder ends up empty.
    @Test func movesASessionsFilesAcross() throws {
        let session = try folder("session"), documents = try folder("documents")
        defer { [session, documents].forEach { try? FileManager.default.removeItem(at: $0) } }
        try Data("dng".utf8).write(to: session.appendingPathComponent("IMG-1.dng"))
        try Data("heic".utf8).write(to: session.appendingPathComponent("IMG-1.heic"))

        #expect(LockScreenCaptures.moveFiles(from: session, to: documents) == 2)
        #expect(try Data(contentsOf: documents.appendingPathComponent("IMG-1.dng")) == Data("dng".utf8))
        #expect(FileManager.default.fileExists(atPath: documents.appendingPathComponent("IMG-1.heic").path))
        #expect(try FileManager.default.contentsOfDirectory(atPath: session.path).isEmpty)
    }

    @Test func theCopiesStayOutOfBackups() throws {
        let session = try folder("session"), documents = try folder("documents")
        defer { [session, documents].forEach { try? FileManager.default.removeItem(at: $0) } }
        try Data("clip".utf8).write(to: session.appendingPathComponent("clip-1.mov"))
        LockScreenCaptures.moveFiles(from: session, to: documents)
        let values = try documents.appendingPathComponent("clip-1.mov").resourceValues(forKeys: [
            .isExcludedFromBackupKey
        ])
        #expect(values.isExcludedFromBackup == true)
    }

    /// A name that's already taken is left in the session folder rather than overwriting a capture.
    @Test func neverOverwritesWhatIsAlreadyThere() throws {
        let session = try folder("session"), documents = try folder("documents")
        defer { [session, documents].forEach { try? FileManager.default.removeItem(at: $0) } }
        try Data("new".utf8).write(to: session.appendingPathComponent("IMG-1.dng"))
        try Data("old".utf8).write(to: documents.appendingPathComponent("IMG-1.dng"))

        #expect(LockScreenCaptures.moveFiles(from: session, to: documents) == 0)
        #expect(try Data(contentsOf: documents.appendingPathComponent("IMG-1.dng")) == Data("old".utf8))
        #expect(FileManager.default.fileExists(atPath: session.appendingPathComponent("IMG-1.dng").path))
    }

    @Test func anEmptyOrMissingSessionMovesNothing() throws {
        let documents = try folder("documents")
        defer { try? FileManager.default.removeItem(at: documents) }
        #expect(LockScreenCaptures.moveFiles(from: documents.appendingPathComponent("gone"), to: documents) == 0)
    }

    private func photo(_ id: String, file: String) -> SavedPhoto {
        SavedPhoto(assetID: id, files: [file], savedAt: Date(timeIntervalSince1970: 0))
    }

    /// The extension can't write the app group's log, so its session folder carries one that the app merges in.
    @Test func aSessionsLogIsMergedIntoTheAppsLogAndNotMovedWithThePhotos() throws {
        let session = try folder("session"), documents = try folder("documents"), shared = try folder("shared")
        defer { [session, documents, shared].forEach { try? FileManager.default.removeItem(at: $0) } }
        let appLog = SavedPhotoLog(url: shared.appendingPathComponent("saved-photos.json"))
        appLog.append([photo("old", file: "IMG-0.heic")])
        let sessionLog = SavedPhotoLog(url: session.appendingPathComponent(LockScreenCaptures.logFileName))
        sessionLog.append([photo("a", file: "IMG-1.dng"), photo("b", file: "IMG-2.heic")])
        try Data("dng".utf8).write(to: session.appendingPathComponent("IMG-1.dng"))

        #expect(LockScreenCaptures.mergeLog(in: session, into: appLog) == 2)
        LockScreenCaptures.moveFiles(from: session, to: documents)
        #expect(appLog.load().map(\.assetID) == ["old", "a", "b"])
        #expect(try FileManager.default.contentsOfDirectory(atPath: documents.path) == ["IMG-1.dng"])
    }

    @Test func aSessionLogIsKeptWhenThereIsNowhereToMergeItYet() throws {
        let session = try folder("session")
        defer { try? FileManager.default.removeItem(at: session) }
        let sessionLog = SavedPhotoLog(url: session.appendingPathComponent(LockScreenCaptures.logFileName))
        sessionLog.append([photo("a", file: "IMG-1.dng")])

        #expect(LockScreenCaptures.mergeLog(in: session, into: nil) == 0)
        #expect(sessionLog.load().count == 1)
    }

    @Test func aSessionWithoutALogMergesNothing() throws {
        let session = try folder("session"), shared = try folder("shared")
        defer { [session, shared].forEach { try? FileManager.default.removeItem(at: $0) } }
        let appLog = SavedPhotoLog(url: shared.appendingPathComponent("saved-photos.json"))
        #expect(LockScreenCaptures.mergeLog(in: session, into: appLog) == 0)
        #expect(appLog.load().isEmpty)
    }

    /// In the app there's no Lock Screen session, so copies go to Documents.
    @Test func theAppHasNoSessionFolder() {
        #expect(LockScreenCaptures.sessionDirectory == nil)
    }
}
