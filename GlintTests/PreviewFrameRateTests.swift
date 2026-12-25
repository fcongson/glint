import AVFoundation
import Testing

@testable import Glint

extension CameraTests {
    @Suite("Preview frame rate")
    struct PreviewFrameRateTests {
        #if targetEnvironment(simulator)
            private static let onPhone = false
        #else
            private static let onPhone = true
        #endif

        @Test func pressureLowersTheNormalRate() {
            #expect(PreviewFrameRate.target(isReduced: false) == PreviewFrameRate.normal)
            #expect(PreviewFrameRate.target(isReduced: true) == PreviewFrameRate.reduced)
            #expect(PreviewFrameRate.reduced < PreviewFrameRate.normal)
        }

        @Test(.enabled(if: onPhone, "needs a camera"))
        func thePhotoPreviewKeepsItsRateThroughTheThingsThatResetIt() async throws {
            let session = CaptureSession(viewfinder: nil)
            await session.configureAndStart()
            defer { session.enqueue { $0.setRunning(false) } }
            let normal = 1 / Double(PreviewFrameRate.normal), reduced = 1 / Double(PreviewFrameRate.reduced)

            #expect(await session.shortestFrame == normal)
            await session.setFrameRateReduced(true)
            #expect(await session.shortestFrame == reduced)
            await session.setFrameRateReduced(false)
            #expect(await session.shortestFrame == normal)

            await session.setCaptureMode(video: true, format: VideoFormat(), withAudio: false)
            await session.setCaptureMode(video: false, format: VideoFormat(), withAudio: false)
            #expect(await session.shortestFrame == normal)
        }

        @Test(.enabled(if: onPhone, "needs a camera"))
        func everyLensRunsThePreviewAtTheNormalRate() async throws {
            let session = CaptureSession(viewfinder: nil)
            await session.configureAndStart()
            defer { session.enqueue { $0.setRunning(false) } }
            let normal = 1 / Double(PreviewFrameRate.normal)

            let devices = await session.lensDeviceIDs
            try #require(devices.count > 1, "a phone with one camera has nothing to switch between")
            for id in devices + devices.prefix(1) {
                await session.switchLens(to: Lens(id: id, fieldOfView: 60, mainFieldOfView: 60))
                #expect(await session.lensInUse == id)
                #expect(await session.shortestFrame == normal)
            }
        }
    }
}

extension CaptureSession {
    fileprivate var lensDeviceIDs: [String] { lensDevices.keys.sorted() }
    fileprivate var lensInUse: String? { device?.uniqueID }
    fileprivate var shortestFrame: Double? { device?.activeVideoMinFrameDuration.seconds }
}
