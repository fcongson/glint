import Foundation

/// The Lock Screen session folders the app has seen but not yet let go of. A session can still be saving when the
/// app opens (unlocking straight after a shot), so a folder is only released once nothing has arrived in it for
/// `quietPeriod`; until then the app keeps looking again.
struct LockScreenFolders {
    static let quietPeriod: TimeInterval = 60

    private var lastActivity: [URL: Date] = [:]

    var isEmpty: Bool { lastActivity.isEmpty }
    var pending: [URL] { Array(lastActivity.keys) }

    /// Notes that `folder` exists, or (with `found` above zero) that something just arrived in it.
    mutating func record(_ folder: URL, found: Int = 0, at now: Date) {
        if found > 0 || lastActivity[folder] == nil { lastActivity[folder] = now }
    }

    /// Folders quiet for long enough, which are dropped from the pending set and can be released.
    mutating func takeFinished(at now: Date) -> [URL] {
        let finished = lastActivity.filter { now.timeIntervalSince($0.value) >= Self.quietPeriod }.map(\.key)
        for folder in finished { lastActivity[folder] = nil }
        return finished
    }

    mutating func forget(_ folder: URL) { lastActivity[folder] = nil }
}
