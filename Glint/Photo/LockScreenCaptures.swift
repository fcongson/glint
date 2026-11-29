import Foundation
import os

#if !LOCKED_CAPTURE
    import LockedCameraCapture
#endif

/// The copies of captures made from the Lock Screen. The capture extension can't reach the app's Documents folder,
/// so it writes them to the folder the system gives each Lock Screen session, and the app moves them into
/// Documents when it's next opened. (The Photos copy is saved straight away, from the extension.)
enum LockScreenCaptures {
    private static let directory = OSAllocatedUnfairLock<URL?>(initialState: nil)

    /// The current Lock Screen session's folder. Nil in the app, where copies go straight to Documents.
    static var sessionDirectory: URL? { directory.withLock { $0 } }

    /// The log of what a Lock Screen session saved, kept in the session's folder. The extension can't write the
    /// log in the app group (it fails there), but it can write here, and the app merges this into the real one.
    static let logFileName = "saved-photos.json"

    /// Where a photo saved now is noted: the session's folder in the Lock Screen camera, else the app's own log.
    static var logForSavedPhotos: SavedPhotoLog? {
        sessionDirectory.map { SavedPhotoLog(url: $0.appendingPathComponent(logFileName)) } ?? SavedPhotoLog.shared
    }

    /// Called by the capture extension as its session starts.
    static func begin(in url: URL) {
        directory.withLock { $0 = url }
    }

    /// Moves every file in `folder` into `destination`, keeping names (they're timestamped, so they don't
    /// collide; one that somehow does is left where it is). Returns how many were moved.
    @discardableResult
    static func moveFiles(from folder: URL, to destination: URL) -> Int {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        var moved = 0
        for file in files where !file.hasDirectoryPath {
            let target = destination.appendingPathComponent(file.lastPathComponent)
            guard (try? FileManager.default.moveItem(at: file, to: target)) != nil else { continue }
            MediaLibrary.excludeFromBackup(target)
            moved += 1
        }
        return moved
    }

    #if !LOCKED_CAPTURE
        /// Merges the log a Lock Screen session kept in `folder` into `log`, then removes it so it isn't moved into
        /// Documents with the photos. Returns how many photos it held.
        @discardableResult
        static func mergeLog(in folder: URL, into log: SavedPhotoLog?) -> Int {
            let file = folder.appendingPathComponent(logFileName)
            let photos = SavedPhotoLog(url: file).load()
            guard let log, !photos.isEmpty else { return 0 }
            log.append(photos)
            try? FileManager.default.removeItem(at: file)
            return photos.count
        }

        /// In the app: brings in what Lock Screen sessions left, now and as more arrive. A session can still be saving
        /// when the app opens, so each folder is looked at again every few seconds and only released to the system
        /// once it has been quiet for a while (`LockScreenFolders`). Runs for as long as the app does.
        @available(iOS 18.0, *)
        static func collect(refreshing library: ShotLibrary) async {
            guard let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else {
                return
            }
            let folders = OSAllocatedUnfairLock(initialState: LockScreenFolders())
            func sweep() async {
                var found = 0
                for folder in folders.withLock({ $0.pending }) {
                    let merged = mergeLog(in: folder, into: .shared)
                    let moved = moveFiles(from: folder, to: documents)
                    folders.withLock { $0.record(folder, found: merged + moved, at: Date()) }
                    found += merged + moved
                }
                for folder in folders.withLock({ $0.takeFinished(at: Date()) }) {
                    try? await LockedCameraCaptureManager.shared.invalidateSessionContent(at: folder)
                }
                if found > 0 { await library.showLatestSaved() }  // the photos are in the log now
            }
            let recheck = Task {
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(5))
                    if !folders.withLock({ $0.isEmpty }) { await sweep() }
                }
            }
            defer { recheck.cancel() }
            for await update in LockedCameraCaptureManager.shared.sessionContentUpdates {
                switch update {
                case .initial(let urls): for url in urls { folders.withLock { $0.record(url, at: Date()) } }
                case .added(let url): folders.withLock { $0.record(url, at: Date()) }
                case .removed(let url): folders.withLock { $0.forget(url) }
                @unknown default: break
                }
                await sweep()
            }
        }
    #endif
}
