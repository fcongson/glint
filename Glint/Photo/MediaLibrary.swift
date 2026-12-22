import CoreLocation
import Foundation
import Photos
import os

/// Saves finished captures: a copy in the app's Documents folder, plus the Photos library.
/// `report` receives a short user-facing result ("Saved", "Photos access denied", …) and may be called on any queue.
enum RAWImage {
    /// The type of a DNG, as Photos and Core Image take it. `UTType.dng` needs iOS 18.
    static let typeIdentifier = "com.adobe.raw-image"
}

enum MediaLibrary {
    private static let timestampFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyyMMdd-HHmmss"
        return f
    }()

    /// Where the app's own copies go: Documents, or on the Lock Screen the capture session's folder, which Glint
    /// moves into Documents the next time it's opened (see `LockScreenCaptures`).
    private static var documentsDirectory: URL? {
        LockScreenCaptures.sessionDirectory
            ?? FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
    }

    /// Notes a photo in the log review reads from, with the Documents copies of it, from inside the change that
    /// creates its asset. Doing it in Photos' completion handler instead lost it for every Lock Screen shot: the
    /// session can end before Photos calls back. An asset that then isn't created just stops resolving. In the
    /// Lock Screen camera the note goes in the session's folder, which the app merges (`LockScreenCaptures`).
    private static func note(_ id: String?, files: [String]) {
        let log = LockScreenCaptures.logForSavedPhotos
        guard let id, let log else {
            Log.photos.error(
                "[\(Log.copy, privacy: .public)] saved photo not logged: asset id \(id != nil), log \(log != nil)"
            )
            return
        }
        log.append(SavedPhoto.entries(assetIDs: [id], files: [files], savedAt: Date()))
    }

    /// The capture ID keeps file names unique when several shots land in the same second.
    /// `location` tags the Photos copy only; the Documents copy is saved as captured.
    static func savePhoto(
        _ data: Data, isRAW: Bool, captureID: Int64, location: CLLocation?, report: @escaping @Sendable (String) -> Void
    ) {
        let name = "IMG-\(timestampFormatter.string(from: Date()))-\(captureID).\(isRAW ? "dng" : "heic")"
        if let dir = documentsDirectory {
            do { try writeToDocuments(data, at: dir.appendingPathComponent(name)) } catch {
                report("Save failed: \(error.localizedDescription)")
            }
        }
        requestAddAccess { granted in
            guard granted else { report("Photos access denied"); return }
            PHPhotoLibrary.shared().performChanges({
                let options = PHAssetResourceCreationOptions()
                if isRAW { options.uniformTypeIdentifier = RAWImage.typeIdentifier }
                let request = PHAssetCreationRequest.forAsset()
                request.location = location
                request.addResource(with: .photo, data: data, options: options)
                note(request.placeholderForCreatedAsset?.localIdentifier, files: [name])
            }) { ok, error in
                report(ok ? "Saved" : "Save failed: \(error?.localizedDescription ?? "?")")
            }
        }
    }

    /// RAW+HEIC: both files in Documents under one name, and one Photos asset, the HEIC with the DNG as its
    /// RAW alternate (as a camera's RAW+JPEG pair imports).
    static func savePhotoPair(
        heic: Data, dng: Data, captureID: Int64, location: CLLocation?,
        report: @escaping @Sendable (String) -> Void
    ) {
        let base = "IMG-\(timestampFormatter.string(from: Date()))-\(captureID)"
        if let dir = documentsDirectory {
            do {
                try writeToDocuments(heic, at: dir.appendingPathComponent(base + ".heic"))
                try writeToDocuments(dng, at: dir.appendingPathComponent(base + ".dng"))
            } catch {
                report("Save failed: \(error.localizedDescription)")
            }
        }
        // Photos refuses (error 3300) a RAW alternate given as data; it accepts one given as a file. So the DNG goes
        // through a temporary file, which Photos moves into the library.
        let tempDNG = FileManager.default.temporaryDirectory.appendingPathComponent(base + ".dng")
        let removeTemp: @Sendable () -> Void = { try? FileManager.default.removeItem(at: tempDNG) }
        requestAddAccess { granted in
            guard granted else { report("Photos access denied"); return }
            do {
                try dng.write(to: tempDNG)
            } catch {
                saveSeparately(heic: heic, dng: dng, base: base, location: location, report: report)
                return
            }
            PHPhotoLibrary.shared().performChanges({
                let request = PHAssetCreationRequest.forAsset()
                request.location = location
                request.addResource(with: .photo, data: heic, options: nil)
                let options = rawOptions
                options.shouldMoveFile = true
                request.addResource(with: .alternatePhoto, fileURL: tempDNG, options: options)
                note(request.placeholderForCreatedAsset?.localIdentifier, files: [base + ".heic", base + ".dng"])
            }) { ok, _ in
                removeTemp()  // already gone if Photos moved it
                if ok { report("Saved"); return }
                saveSeparately(heic: heic, dng: dng, base: base, location: location, report: report)
            }
        }
    }

    /// If Photos still won't take the pair, keep both as separate photos rather than lose either.
    private static func saveSeparately(
        heic: Data, dng: Data, base: String, location: CLLocation?,
        report: @escaping @Sendable (String) -> Void
    ) {
        PHPhotoLibrary.shared().performChanges({
            for (name, data) in [(base + ".heic", heic), (base + ".dng", dng)] {
                let request = PHAssetCreationRequest.forAsset()
                request.location = location
                request.addResource(with: .photo, data: data, options: name.hasSuffix(".dng") ? rawOptions : nil)
                note(request.placeholderForCreatedAsset?.localIdentifier, files: [name])
            }
        }) { ok, error in
            report(
                ok
                    ? "Saved RAW and HEIC as separate photos"
                    : "Save failed: \(error?.localizedDescription ?? "?")")
        }
    }

    private static var rawOptions: PHAssetResourceCreationOptions {
        let options = PHAssetResourceCreationOptions()
        options.uniformTypeIdentifier = RAWImage.typeIdentifier
        return options
    }

    /// Copies a finished recording into Documents, adds it to Photos, then deletes the temporary file. It's noted in
    /// the log beside the photos, so review can find it. `saved` says whether it reached Photos.
    static func saveVideo(
        at tempURL: URL, report: @escaping @Sendable (String) -> Void,
        saved: @escaping @Sendable (Bool) -> Void = { _ in }
    ) {
        if let dir = documentsDirectory {
            do {
                let copy = dir.appendingPathComponent(tempURL.lastPathComponent)
                try FileManager.default.copyItem(at: tempURL, to: copy)
                excludeFromBackup(copy)
            } catch { report("Save failed: \(error.localizedDescription)") }
        }
        let removeTemp: @Sendable () -> Void = { try? FileManager.default.removeItem(at: tempURL) }
        requestAddAccess { granted in
            guard granted else { report("Photos access denied"); removeTemp(); return }
            PHPhotoLibrary.shared().performChanges({
                let request = PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: tempURL)
                note(request?.placeholderForCreatedAsset?.localIdentifier, files: [tempURL.lastPathComponent])
            }) { ok, _ in
                report(ok ? "Video saved" : "Video save failed")
                saved(ok)
                removeTemp()
            }
        }
    }

    private static func writeToDocuments(_ data: Data, at url: URL) throws {
        try data.write(to: url)
        excludeFromBackup(url)
    }

    /// The Documents copies stay on the phone (and in Files) but out of iCloud and computer backups: the same
    /// capture is already in Photos, which has its own backup, and DNGs and ProRes clips would fill a backup fast.
    static func excludeFromBackup(_ url: URL) {
        var url = url
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? url.setResourceValues(values)
    }

    /// Asks for add-only Photos access (prompting the first time). `completion(true)` means saving is allowed.
    private static func requestAddAccess(_ completion: @escaping @Sendable (Bool) -> Void) {
        PHPhotoLibrary.requestAuthorization(for: .addOnly) { status in
            completion(status == .authorized || status == .limited)
        }
    }
}
