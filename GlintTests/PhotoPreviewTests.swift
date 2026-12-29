import Foundation
import Testing

@testable import Glint

/// PREVIEW in SET: when the viewfinder shows the photo's exposure, and what pauses it.
@MainActor
@Suite("Photo preview")
struct PhotoPreviewTests {
    private func showsPhoto(_ aids: ViewfinderAidsModel, in mode: CaptureMode = .photo) -> Bool {
        aids.viewfinderSettings(isAutofocus: true, mode: mode)?.showsPhotoExposure ?? false
    }

    @Test func thePhotosExposureShowsInPhotoAndNeverInVideo() {
        let aids = ViewfinderAidsModel(isGPUAvailable: true)
        #expect(aids.previewStyle == .photo)
        #expect(showsPhoto(aids) && !showsPhoto(aids, in: .video))
        #expect(aids.viewfinderSettings(isAutofocus: true, mode: .video) == nil)
        #expect(aids.viewfinderSettings(isAutofocus: true, mode: .photo)?.needsFullResolution == false)
    }

    @Test func choosingTheCamerasPreviewLeavesNothingToDraw() {
        let aids = ViewfinderAidsModel(isGPUAvailable: true)
        var changes = 0
        aids.analysisChanged = { changes += 1 }
        aids.setPreviewStyle(.camera)
        aids.setPreviewStyle(.camera)
        #expect(changes == 1)
        #expect(aids.viewfinderSettings(isAutofocus: true, mode: .photo) == nil)
    }

    @Test func withoutTheGPUTheCamerasPreviewShows() {
        let aids = ViewfinderAidsModel(isGPUAvailable: false)
        aids.setPreviewStyle(.photo)
        aids.restore(SavedSettings(previewStyle: .photo))
        #expect(aids.previewStyle == .camera && !showsPhoto(aids))
    }

    @Test func lowPowerModeShowsTheCamerasPreviewUntilItEnds() {
        let aids = ViewfinderAidsModel(isGPUAvailable: true)
        #expect(aids.lowPowerModeChanged(true)?.contains("camera's preview") == true)
        #expect(!showsPhoto(aids) && aids.shownPreviewStyle == .camera)
        #expect(aids.previewStyle == .photo)  // what's saved
        _ = aids.lowPowerModeChanged(false)
        #expect(showsPhoto(aids))
    }

    /// The look and exposure are what the photo is judged by, so they outlast the aids.
    @Test func thePhotoPreviewStaysWhileThePhoneIsHotUntilItsCritical() {
        let aids = ViewfinderAidsModel(isGPUAvailable: true)
        aids.setPeakingShow(.always)
        #expect(
            aids.pressureChanged(from: .nominal, to: .serious, lowPowerModeIsOn: false)
                == "iPhone is hot: peaking and zebras off for now")
        #expect(showsPhoto(aids) && !aids.isPeakingShown(isAutofocus: true))
        #expect(
            aids.pressureChanged(from: .serious, to: .critical, lowPowerModeIsOn: false)
                == "iPhone is hot: camera's preview for now")
        #expect(!showsPhoto(aids) && aids.previewStyle == .photo)
        #expect(
            aids.pressureChanged(from: .critical, to: .serious, lowPowerModeIsOn: false)
                == "Cooler again: photo preview back on")
        #expect(showsPhoto(aids) && !aids.isPeakingShown(isAutofocus: true))
        #expect(
            aids.pressureChanged(from: .serious, to: .nominal, lowPowerModeIsOn: false)
                == "Cooler again: peaking and zebras back on")
        #expect(showsPhoto(aids) && aids.isPeakingShown(isAutofocus: true))
    }

    @Test func goingStraightToCriticalPausesEverythingAtOnce() {
        let aids = ViewfinderAidsModel(isGPUAvailable: true)
        #expect(
            aids.pressureChanged(from: .nominal, to: .critical, lowPowerModeIsOn: false)
                == "iPhone is hot: camera's preview, aids off for now")
        #expect(!showsPhoto(aids))
        #expect(
            aids.pressureChanged(from: .critical, to: .fair, lowPowerModeIsOn: false)
                == "Cooler again: photo preview and aids back on")
        #expect(showsPhoto(aids))
    }

    @Test func smallChangesOfPressureSayNothing() {
        let aids = ViewfinderAidsModel(isGPUAvailable: true)
        #expect(aids.pressureChanged(from: .nominal, to: .fair, lowPowerModeIsOn: false) == nil)
        #expect(aids.pressureChanged(from: .fair, to: .nominal, lowPowerModeIsOn: false) == nil)
        #expect(showsPhoto(aids))
    }

    @Test func chosenDuringAPauseItComesBackAndStays() {
        let aids = ViewfinderAidsModel(isGPUAvailable: true)
        _ = aids.lowPowerModeChanged(true)
        aids.setPreviewStyle(.photo)
        #expect(showsPhoto(aids))
        _ = aids.lowPowerModeChanged(false)
        #expect(showsPhoto(aids))
    }

    @Test func theCamerasPreviewStaysThroughAPause() {
        let aids = ViewfinderAidsModel(isGPUAvailable: true)
        aids.setPeakingShow(.off)
        aids.setPreviewStyle(.camera)
        #expect(aids.lowPowerModeChanged(true) == nil)
        _ = aids.lowPowerModeChanged(false)
        #expect(aids.previewStyle == .camera && !showsPhoto(aids))
    }

    @Test func theChoiceIsSavedAndOlderSavesStartOnThePhotos() {
        let aids = ViewfinderAidsModel(isGPUAvailable: true)
        aids.setPreviewStyle(.camera)
        var saved = SavedSettings()
        aids.record(in: &saved)
        #expect(saved.previewStyle == .camera)
        let next = ViewfinderAidsModel(isGPUAvailable: true)
        next.restore(saved)
        #expect(next.previewStyle == .camera)
        let older = ViewfinderAidsModel(isGPUAvailable: true)
        older.restore(SavedSettings())
        #expect(older.previewStyle == .photo)
    }
}
