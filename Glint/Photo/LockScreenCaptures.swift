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

        /// In the app: brings in what Lock Screen sessions left, now and as more arrive, and tells the system each
        /// folder is finished with. Runs for as long as the app does.
        @available(iOS 18.0, *)
        static func collect(refreshing library: ShotLibrary) async {
            guard let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else {
                return
            }
            for await update in LockedCameraCaptureManager.shared.sessionContentUpdates {
                let folders: [URL]
                switch update {
                case .initial(let urls): folders = urls
                case .added(let url): folders = [url]
                case .removed: folders = []
                @unknown default: folders = []
                }
                for folder in folders {
                    mergeLog(in: folder, into: .shared)
                    moveFiles(from: folder, to: documents)
                    try? await LockedCameraCaptureManager.shared.invalidateSessionContent(at: folder)
                }
                await library.showLatestSaved()  // the photos are in the log now: the thumbnail can show them
            }
        }
    #endif
}
