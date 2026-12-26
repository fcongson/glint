import Photos
import XCTest

/// Glint on a real phone: the sequence that went wrong by hand (use the Lock Screen camera, then open the app), and
/// what a captured photo comes out as. Needs a phone on iOS 18 with no passcode (the tests can't type one), Glint's
/// Lock Screen control already added to the Lock Screen, and access to Photos (the capture tests read the size of the
/// photo they take, then delete it; it stays in Recently Deleted for 30 days). Lay the phone flat: charging on its
/// side it shows StandBy, which has no Lock Screen button to press.
///
/// The Lock Screen steps drive Springboard, which Apple doesn't document, so they're best effort: if one can't find
/// what it expects, the test says which step and stops instead of guessing.
@MainActor
final class LockScreenSequenceTests: XCTestCase {
    private let app = XCUIApplication(bundleIdentifier: "com.frankcongson.glint")
    /// The Lock Screen camera runs as the capture extension, in its own process.
    private let lockCamera = XCUIApplication(bundleIdentifier: "com.frankcongson.glint.GlintCapture")
    private let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    /// The photo format readout in the top bar, e.g. "HEIC, Square, Neutral look".
    private var readout: String {
        (app.buttons["Photo format"].value as? String) ?? "(no readout)"
    }

    private func openSettings() {
        app.buttons["Photo format"].tap()
    }

    /// An option button in SET, by what VoiceOver calls it ("HEIC", "RAW", "Square").
    private func choose(_ option: String, in root: XCUIApplication? = nil) {
        (root ?? app).buttons[option].firstMatch.tap()
    }

    private func lock() throws {
        // XCUIDevice has no public lock; the private selector is what the system's own UI tests use.
        let device = XCUIDevice.shared
        let selector = NSSelectorFromString("pressLockButton")
        try XCTSkipUnless(device.responds(to: selector), "This Xcode can't press the lock button")
        _ = device.perform(selector)
    }

    /// The app on its camera screen, as launched fresh, in PHOTO: these tests are about stills, and the phone may
    /// have been left in VIDEO, which the app remembers.
    private func launchApp() {
        app.launch()
        XCTAssertTrue(app.buttons["PHOTO"].waitForExistence(timeout: 10), "the capture mode switch")
        app.buttons["PHOTO"].tap()
        XCTAssertTrue(app.buttons["Photo format"].waitForExistence(timeout: 10), "the app's camera screen")
    }

    /// One trip to the Lock Screen camera and back: lock, wake, open Glint's control, give the camera time to start,
    /// then open the app and check it didn't say the camera was in use. Its screen isn't exposed to UI tests, so a
    /// screenshot is kept to look at, and what it did is in the logs (Log.swift's "extension" lines).
    private func lockScreenRound(_ n: Int) throws {
        app.terminate()
        try lock()
        sleep(1)
        try lock()  // wakes it again
        XCTAssertTrue(springboard.wait(for: .runningForeground, timeout: 5), "round \(n): Lock Screen")
        let control = springboard.buttons["Glint"]
        if !control.waitForExistence(timeout: 5) {
            XCTFail(
                "round \(n): Glint's control on the Lock Screen. Springboard shows:\n\(springboard.debugDescription)")
        }
        control.press(forDuration: 1)  // a Lock Screen button ignores a tap
        sleep(6)
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "round \(n): Lock Screen camera"
        shot.lifetime = .keepAlways
        add(shot)

        launchApp()
        XCTAssertFalse(
            app.staticTexts["Camera in use by another app"].waitForExistence(timeout: 3),
            "round \(n): the app was told the camera was in use")
    }

    func testAppOpensAfterTheLockScreenCameraWithoutAnErrorAndWithItsSettings() throws {
        launchApp()
        openSettings()
        choose("HEIC")
        choose("Square")
        XCTAssertTrue(readout.hasPrefix("HEIC, Square"), "the settings applied in the app (readout: \(readout))")
        sleep(1)  // they're saved a moment after they change

        try lockScreenRound(1)
        XCTAssertTrue(
            readout.hasPrefix("HEIC, Square"),
            "the app's settings survived the Lock Screen camera (readout: \(readout))")
    }

    /// A single pass can't show a release that only sometimes happens, so go round a few times.
    func testTheCameraIsReleasedEveryTimeNotJustOnce() throws {
        launchApp()
        for n in 1...4 { try lockScreenRound(n) }
    }

    // MARK: Settings

    func testSettingsSurviveQuittingAndReopening() throws {
        launchApp()
        openSettings()
        choose("HEIC")
        choose("16 by 9")
        XCTAssertTrue(readout.hasPrefix("HEIC, 16 by 9"), "readout: \(readout)")
        sleep(1)  // they're saved a moment after they change
        app.terminate()

        launchApp()
        XCTAssertTrue(readout.hasPrefix("HEIC, 16 by 9"), "the settings were gone after reopening (\(readout))")
    }

    func testRawIsUncroppedSoAspectIsGreyedOut() throws {
        launchApp()
        openSettings()
        choose("RAW")
        XCTAssertEqual(readout, "RAW, 4 by 3, full sensor")
        for aspect in ["3 by 2", "Square", "16 by 9"] {
            XCTAssertFalse(app.buttons[aspect].firstMatch.isEnabled, "\(aspect) can be chosen while FILE is RAW")
        }
    }

    // MARK: A captured photo

    /// Photos calls the change block on its own queue, so it can't be written inside this main-actor class.
    nonisolated private static func deletePhoto(id: String) async throws {
        try await PHPhotoLibrary.shared().performChanges {
            let assets = PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil)
            PHAssetChangeRequest.deleteAssets(assets)
        }
    }

    private func photoIDs() -> Set<String> {
        let result = PHAsset.fetchAssets(with: .image, options: nil)
        var ids = Set<String>()
        result.enumerateObjects { asset, _, _ in ids.insert(asset.localIdentifier) }
        return ids
    }

    /// What Photos' permission prompt calls its yes, across iOS versions.
    private static let allowLabels = ["Allow Full Access", "Allow Access to All Photos", "OK", "Allow"]

    /// Taps the first of `labels` that `alert` has. Returns whether there was one.
    @discardableResult
    private static func tap(_ labels: [String], in alert: XCUIElement) -> Bool {
        for label in labels where alert.buttons[label].firstMatch.exists {
            alert.buttons[label].firstMatch.tap()
            return true
        }
        return false
    }

    /// Answers Photos' permission prompt if it comes up; remove the monitor this returns when done.
    private func allowPhotosAccessWhenAsked() -> any NSObjectProtocol {
        addUIInterruptionMonitor(withDescription: "Photos access") { Self.tap(Self.allowLabels, in: $0) }
    }

    /// Deleting from Photos asks the system for a confirmation; this taps Delete if it comes up within 10 seconds.
    private func confirmDeletion() {
        let confirm = springboard.alerts.firstMatch
        if confirm.waitForExistence(timeout: 10) { Self.tap(["Delete", "Delete Photo"], in: confirm) }
    }

    /// Takes one photo with FILE, and ASPECT where it can be chosen, and gives back its Photos identifier: the one
    /// photo that wasn't there before.
    private func takePhoto(file: String, aspect: String? = nil) async throws -> String {
        launchApp()
        app.tap()  // lets the interruption monitor see any permission prompt that's up
        openSettings()
        choose(file)
        if let aspect, app.buttons[aspect].firstMatch.isEnabled { choose(aspect) }
        app.buttons["Done"].tap()  // close SET

        let status = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        try XCTSkipUnless(status == .authorized, "The tests need access to Photos to find the new photo")
        let before = photoIDs()
        app.buttons["Take photo"].tap()
        for _ in 0..<40 {
            if let id = photoIDs().subtracting(before).first { return id }
            try await Task.sleep(for: .milliseconds(500))
        }
        return try XCTUnwrap(photoIDs().subtracting(before).first, "no new photo reached Photos within 20 seconds")
    }

    /// Takes one photo and gives back its size in pixels, then deletes it. The size is read first and the photo
    /// deleted before anything is judged, so a failure doesn't leave test photos behind.
    private func capture(file: String, aspect: String) async throws -> (width: Int, height: Int) {
        let allow = allowPhotosAccessWhenAsked()
        defer { removeUIInterruptionMonitor(allow) }

        let id = try await takePhoto(file: file, aspect: aspect)
        let photo = try XCTUnwrap(
            PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil).firstObject, "the new photo can't be read")
        let size = (width: photo.pixelWidth, height: photo.pixelHeight)

        let deletion = Task.detached { try await Self.deletePhoto(id: id) }
        confirmDeletion()
        try await deletion.value
        XCTAssertFalse(photoIDs().contains(id), "the test photo is still in the library")
        return size
    }

    /// Long side over short side, so a photo counts the same whichever way it's stored.
    private func ratio(_ size: (width: Int, height: Int)) -> Double {
        Double(max(size.width, size.height)) / Double(min(size.width, size.height))
    }

    func testEveryAspectComesOutAsChosen() async throws {
        for (aspect, expected) in [
            ("4 by 3, full sensor", 4.0 / 3), ("3 by 2", 3.0 / 2), ("Square", 1.0), ("16 by 9", 16.0 / 9),
        ] {
            let size = try await capture(file: "HEIC", aspect: aspect)
            XCTAssertEqual(ratio(size), expected, accuracy: 0.01, "\(aspect) came out \(size.width) x \(size.height)")
        }
    }

    func testRawPlusHEICCropsItsHEICButRawAloneStaysFullSensor() async throws {
        // Square was chosen last, so RAW+HEIC has something to crop and RAW alone has something to ignore.
        let both = try await capture(file: "RAW+HEIC", aspect: "Square")
        XCTAssertEqual(ratio(both), 1.0, accuracy: 0.01, "RAW+HEIC came out \(both.width) x \(both.height)")

        let raw = try await capture(file: "RAW", aspect: "Square")
        XCTAssertEqual(
            ratio(raw), 4.0 / 3, accuracy: 0.01, "RAW came out \(raw.width) x \(raw.height), not full sensor")
    }

    /// Review shows photos from before this launch, and deleting one there deletes it from Photos. The photo is taken,
    /// the app quit and opened again, and the photo deleted from review, so it's found there only by being on the
    /// list of what Glint saved. Whatever happens it's deleted at the end.
    func testReviewShowsEarlierPhotosAndDeletingThereDeletesFromPhotos() async throws {
        let allow = allowPhotosAccessWhenAsked()
        defer { removeUIInterruptionMonitor(allow) }

        let id = try await takePhoto(file: "HEIC")
        sleep(1)  // the log is written once the save has finished
        defer { if photoIDs().contains(id) { Task.detached { try? await Self.deletePhoto(id: id) } } }

        app.terminate()
        launchApp()
        app.buttons["Review photos"].tap()
        // The first time, Photos asks to let Glint read it; tapping the screen would close review, so answer it directly.
        let prompt = springboard.alerts.firstMatch
        if prompt.waitForExistence(timeout: 3) { Self.tap(Self.allowLabels, in: prompt) }
        let trash = app.buttons["Delete photo"]
        if !trash.waitForExistence(timeout: 15) {
            XCTFail(
                "review didn't open with a photo from before this launch. The app shows:\n\(app.debugDescription)\nSpringboard alerts:\n\(springboard.alerts.debugDescription)"
            )
        }
        trash.tap()
        confirmDeletion()
        var gone = false
        for _ in 0..<20 {
            if !photoIDs().contains(id) { gone = true; break }
            try await Task.sleep(for: .milliseconds(500))
        }
        XCTAssertTrue(gone, "the photo deleted in review is still in Photos")
    }
}
