import Foundation
import Testing

@testable import Glint

/// How the camera screen keeps its settings in step with the other copy of Glint (the app and the Lock Screen
/// camera share them), and what the crop does while FILE is RAW. No camera is started.
@MainActor
@Suite("Camera controller settings")
struct CameraControllerSettingsTests {
    private func emptyDefaults() throws -> UserDefaults {
        let name = "glint.tests.controller-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    /// Waits for a condition the controller reaches on its own, a little after the change that causes it.
    private func eventually(_ condition: () -> Bool) async -> Bool {
        for _ in 0..<100 {
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(20))
        }
        return condition()
    }

    // MARK: Aspect while FILE is RAW

    @Test func rawKeepsTheFullSensorWhateverAspectWasChosen() throws {
        let cam = CameraController(defaults: try emptyDefaults())
        cam.setFileType(.raw)
        cam.setAspect(.oneOne)
        #expect(cam.appliedAspect == .fourThree)
        #expect(!cam.canChooseAspect)
    }

    @Test func heicAndRawPlusHeicApplyTheChosenAspect() throws {
        let cam = CameraController(defaults: try emptyDefaults())
        cam.setAspect(.sixteenNine)
        for type in [PhotoFileType.heic, .rawAndHEIC] {
            cam.setFileType(type)
            #expect(cam.appliedAspect == .sixteenNine)
            #expect(cam.canChooseAspect)
        }
    }

    @Test func theChosenAspectComesBackAfterAWhileOnRaw() throws {
        let cam = CameraController(defaults: try emptyDefaults())
        cam.setFileType(.heic)
        cam.setAspect(.threeTwo)
        cam.setFileType(.raw)
        #expect(cam.aspect == .threeTwo)  // still remembered (and saved)
        cam.setFileType(.heic)
        #expect(cam.appliedAspect == .threeTwo)
    }

    // MARK: Loading and saving

    @Test func aNewCopyStartsFromWhatWasSaved() throws {
        let defaults = try emptyDefaults()
        SavedSettings(fileType: .heic, aspect: .oneOne, isGridEnabled: true).save(to: defaults)
        let cam = CameraController(defaults: defaults)
        #expect(cam.fileType == .heic)
        #expect(cam.aspect == .oneOne)
        #expect(cam.isGridEnabled)
    }

    @Test func theToolRowLayoutIsSavedAndComesBack() throws {
        let defaults = try emptyDefaults()
        var layout = ToolRowLayout()
        layout.place(.level, inSlot: 3, for: .photo)
        SavedSettings(toolRow: layout).save(to: defaults)
        let cam = CameraController(defaults: defaults)
        #expect(cam.toolRow.slots(for: .photo) == layout.slots(for: .photo))
        #expect(cam.savedSettings.toolRow == layout)
    }

    @Test func aNewInstallStartsOnStandardAndSettingsFromBeforeLooksKeepNeutral() throws {
        #expect(CameraController(defaults: try emptyDefaults()).looks.selected == .standard)
        let defaults = try emptyDefaults()
        SavedSettings(fileType: .heic).save(to: defaults)
        #expect(CameraController(defaults: defaults).looks.selected == .neutral)
    }

    @Test func theLookIsSavedAndComesBack() throws {
        let defaults = try emptyDefaults()
        SavedSettings(look: "mono").save(to: defaults)
        let cam = CameraController(defaults: defaults)
        #expect(cam.looks.selected == .mono)
        cam.looks.select(.muted)
        #expect(cam.savedSettings.look == "muted")
    }

    @Test func aShotTakesTheLookAndCropChosenWhenTheShutterIsPressed() throws {
        let cam = CameraController(defaults: try emptyDefaults())
        cam.setFileType(.heic)
        cam.setAspect(.oneOne)
        cam.looks.select(.muted)
        let format = cam.stillFormat
        cam.looks.select(.mono)
        #expect(format == StillFormat(fileType: .heic, aspect: .oneOne, look: .muted))
    }

    @Test func theTopBarShowsTheLookOnlyWhereOneWillBeApplied() throws {
        let cam = CameraController(defaults: try emptyDefaults())
        cam.looks.select(.muted)
        cam.setFileType(.raw)
        #expect(cam.shownLook == nil)
        for type in [PhotoFileType.heic, .rawAndHEIC] {
            cam.setFileType(type)
            #expect(cam.shownLook == .muted)
        }
        cam.looks.select(.neutral)
        #expect(cam.shownLook == .neutral)  // a plain develop is still worth naming
    }

    @Test func rawHasNoHEICToGiveALook() throws {
        let cam = CameraController(defaults: try emptyDefaults())
        cam.setFileType(.raw)
        #expect(!cam.canChooseLook)
        for type in [PhotoFileType.heic, .rawAndHEIC] {
            cam.setFileType(type)
            #expect(cam.canChooseLook)
        }
    }

    @Test func theMinimumShutterStartsAtAutoAndIsRestoredAndSaved() async throws {
        let defaults = try emptyDefaults()
        #expect(CameraController(defaults: defaults).minShutter.setting == .auto)
        SavedSettings(minShutter: .s125).save(to: defaults)
        let cam = CameraController(defaults: defaults)
        #expect(cam.minShutter.setting == .s125)

        cam.settingsSync.saveDelay = .milliseconds(20)
        cam.settingsSync.saveAsTheyChange()
        cam.minShutter.set(.faster)
        let saved = await eventually { SavedSettings.load(from: defaults)?.minShutter == .faster }
        #expect(saved)
    }

    @Test func withoutMetalSavedGPUAidsStayOff() throws {
        let defaults = try emptyDefaults()
        SavedSettings(isHistogramEnabled: true, peakingShow: .always, isZebraEnabled: true).save(to: defaults)
        let cam = CameraController(defaults: defaults, viewfinderRenderer: nil)
        #expect(cam.aids.isHistogramEnabled)
        #expect(cam.aids.peakingShow == .off && !cam.aids.isZebraEnabled)
        #expect(!cam.isViewfinderDrawn)
    }

    @Test func leavingTheScreenWithoutChangingAnythingLeavesTheOtherCopysSettingsAlone() throws {
        // This copy has been waiting in memory with its defaults while the other one saved HEIC. Coming back passes
        // through "inactive", which used to save this copy's stale values over those.
        let defaults = try emptyDefaults()
        let cam = CameraController(defaults: defaults)
        let theirs = SavedSettings(fileType: .heic, aspect: .oneOne)
        theirs.save(to: defaults)

        cam.settingsSync.flush()

        #expect(SavedSettings.load(from: defaults) == theirs)
    }

    @Test func aChangeMadeHereIsSavedWhenTheScreenIsLeft() async throws {
        let defaults = try emptyDefaults()
        let cam = CameraController(defaults: defaults)
        cam.settingsSync.saveDelay = .seconds(60)  // so only leaving the screen can have saved it
        cam.settingsSync.saveAsTheyChange()

        cam.setFileType(.heic)
        // The change is noticed a moment later; flushing before then would find nothing to write.
        try? await Task.sleep(for: .milliseconds(100))
        cam.settingsSync.flush()

        #expect(SavedSettings.load(from: defaults)?.fileType == .heic)
    }

    @Test func aChangeIsSavedShortlyAfterItsMade() async throws {
        let defaults = try emptyDefaults()
        let cam = CameraController(defaults: defaults)
        cam.settingsSync.saveDelay = .milliseconds(20)
        cam.settingsSync.saveAsTheyChange()

        cam.setAspect(.sixteenNine)
        cam.setFileType(.rawAndHEIC)

        let saved = await eventually { SavedSettings.load(from: defaults)?.aspect == .sixteenNine }
        #expect(saved)
        #expect(SavedSettings.load(from: defaults)?.fileType == .rawAndHEIC)  // both in the one save
    }

    @Test func nothingIsSavedUntilSomethingChanges() async throws {
        let defaults = try emptyDefaults()
        let cam = CameraController(defaults: defaults)
        cam.settingsSync.saveDelay = .milliseconds(20)
        cam.settingsSync.saveAsTheyChange()

        try? await Task.sleep(for: .milliseconds(150))

        #expect(SavedSettings.load(from: defaults) == nil)
    }

    // MARK: Taking up the other copy's changes

    @Test func beforeTheCameraIsRunningNothingIsReloaded() throws {
        // At launch the settings are loaded by the initialiser; a reload is only for a running camera.
        let defaults = try emptyDefaults()
        let cam = CameraController(defaults: defaults)
        SavedSettings(fileType: .heic, aspect: .oneOne).save(to: defaults)

        cam.reloadSavedSettings()

        #expect(cam.fileType == .raw)
        #expect(cam.aspect == .fourThree)
    }
}

// MARK: ISO and shutter stay on the ruler's stops

extension CameraControllerSettingsTests {
    private func device(minISO: Float, maxISO: Float) -> DeviceInfo {
        DeviceInfo(
            lensID: "wide", limits: ExposureLimits(minISO: minISO, maxISO: maxISO), aperture: 1.6, hasFlash: true,
            hasTorch: true)
    }

    @Test func theShutterRulerFollowsWhatTheCameraReports() throws {
        let cam = CameraController(defaults: try emptyDefaults())
        #expect(cam.shutterStops.first == 8)
        cam.apply(
            DeviceInfo(
                lensID: "wide",
                limits: ExposureLimits(minISO: 50, maxISO: 1600, fastestShutter: 1.0 / 2000, slowestShutter: 1.0 / 30),
                aperture: 1.6, hasFlash: true, hasTorch: true))
        #expect(cam.shutterStops.first == 30)
        #expect(cam.shutterStops.last == 2000)
    }

    @Test func videoOffersNoShutterSlowerThanAFrame() throws {
        let cam = CameraController(defaults: try emptyDefaults())
        #expect(cam.shutterStops.first == 8)
        cam.setCaptureMode(.video)
        let slowest = try #require(cam.shutterStops.first)
        #expect(slowest >= Double(cam.videoFormat.frameRate))
        #expect(cam.shutterStops.last == 8000)
    }

    @Test func aLensRangeThatEndsBetweenStopsLeavesISOOnAStop() throws {
        let cam = CameraController(defaults: try emptyDefaults())
        cam.apply(device(minISO: 32, maxISO: 9009))
        #expect(ExposureScale.allISOStops.contains(cam.iso))

        cam.setManual(true)
        cam.setAuto(.iso, false)
        cam.setISO(32_000)
        cam.apply(device(minISO: 32, maxISO: 9009))
        #expect(cam.iso == 8000)
    }

    @Test func savedISOAndShutterOffTheScaleComeBackOnAStop() throws {
        let defaults = try emptyDefaults()
        var saved = SavedSettings()
        saved.iso = 9009
        saved.shutterDenominator = 47
        defaults.set(try JSONEncoder().encode(saved), forKey: SavedSettings.key)
        let cam = CameraController(defaults: defaults)
        #expect(cam.iso == 10000)
        #expect(cam.shutterDenominator == 50)
    }
}
