import Foundation
import Testing

@testable import Glint

struct LockScreenFoldersTests {
    private let folder = URL(fileURLWithPath: "/session/a")
    private let start = Date(timeIntervalSince1970: 1_000)

    @Test func aNewFolderIsKeptUntilItHasBeenQuiet() {
        var folders = LockScreenFolders()
        folders.record(folder, at: start)
        #expect(folders.takeFinished(at: start.addingTimeInterval(LockScreenFolders.quietPeriod - 1)).isEmpty)
        #expect(folders.takeFinished(at: start.addingTimeInterval(LockScreenFolders.quietPeriod)) == [folder])
        #expect(folders.isEmpty)
    }

    @Test func somethingArrivingRestartsTheWait() {
        var folders = LockScreenFolders()
        folders.record(folder, at: start)
        let later = start.addingTimeInterval(40)
        folders.record(folder, found: 2, at: later)
        #expect(folders.takeFinished(at: start.addingTimeInterval(LockScreenFolders.quietPeriod)).isEmpty)
        #expect(folders.takeFinished(at: later.addingTimeInterval(LockScreenFolders.quietPeriod)) == [folder])
    }

    @Test func lookingAgainWithNothingNewDoesNotRestartTheWait() {
        var folders = LockScreenFolders()
        folders.record(folder, at: start)
        folders.record(folder, at: start.addingTimeInterval(30))
        #expect(folders.takeFinished(at: start.addingTimeInterval(LockScreenFolders.quietPeriod)) == [folder])
    }

    @Test func aForgottenFolderIsNotPending() {
        var folders = LockScreenFolders()
        folders.record(folder, at: start)
        folders.forget(folder)
        #expect(folders.pending.isEmpty)
    }
}
