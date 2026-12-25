import Foundation
import Testing

@testable import Glint

@Suite("Camera covers")
struct CameraCoversTests {
    @Test func nothingCoversTheCameraToStartWith() {
        #expect(!CameraCovers().isCovered)
    }

    @Test(arguments: [CameraCovers.Screen.review, .looks])
    func aScreenCoversTheCameraUntilItGoes(screen: CameraCovers.Screen) {
        var covers = CameraCovers()
        covers.set(screen, isShown: true)
        #expect(covers.isCovered)
        covers.set(screen, isShown: false)
        #expect(!covers.isCovered)
    }

    @Test func closingReviewOverTheLooksListLeavesTheCameraCovered() {
        var covers = CameraCovers()
        covers.set(.looks, isShown: true)
        covers.set(.review, isShown: true)
        covers.set(.review, isShown: false)
        #expect(covers.isCovered)
    }

    @Test func aScreenReportedTwiceStillGoesAtOnce() {
        var covers = CameraCovers()
        covers.set(.looks, isShown: true)
        covers.set(.looks, isShown: true)
        covers.set(.looks, isShown: false)
        #expect(!covers.isCovered)
    }

    @MainActor
    @Test func theCaptureButtonDoesNothingWhileTheCameraIsCovered() throws {
        let name = "glint.tests.covers-\(UUID().uuidString)"
        let cam = CameraController(defaults: try #require(UserDefaults(suiteName: name)))
        cam.setCovered(by: .looks, isShown: true)
        cam.pressCaptureButton()
        #expect(cam.shutterPresses == 0)
    }
}
