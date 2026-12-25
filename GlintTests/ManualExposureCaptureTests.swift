import AVFoundation
import Testing

@testable import Glint

private actor Shots {
    private(set) var found: [(iso: Int, denominator: Int)] = []
    func add(_ info: PhotoInfo) {
        found.append((info.iso ?? 0, Int((1 / (info.exposureSeconds ?? 1)).rounded())))
    }
}

private struct Rig {
    let session: CaptureSession
    let shots: Shots
    let reader: Task<Void, Never>
}

extension CameraTests {
    /// A manual photo is exposed as set, on a real phone. Before the fix, subject autofocus paused around every shutter
    /// press by removing the camera's face output, and the camera exposed the shot by its own auto exposure (ISO 80 at
    /// 1/527 for a dialled ISO 64 at 1/125). Needs a phone with a camera; the Simulator has none.
    @Suite("Manual exposure capture")
    struct ManualExposureCaptureTests {
        #if targetEnvironment(simulator)
            private static let onPhone = false
        #else
            private static let onPhone = true
        #endif

        /// A running session set to ISO 64 at 1/125, stopped afterwards so it can't interrupt the next test's.
        private func withRig(_ body: (CaptureSession, Shots) async throws -> Void) async throws {
            let rig = try await rig()
            defer {
                rig.reader.cancel()
                rig.session.enqueue { $0.setRunning(false) }
            }
            try await body(rig.session, rig.shots)
        }

        private func rig() async throws -> Rig {
            let session = CaptureSession(viewfinder: nil)
            let shots = Shots()
            let events = session.events
            let reader = Task {
                for await event in events {
                    if case .photo(.captured(let photo)) = event { await shots.add(photo.info) }
                }
            }
            await session.configureAndStart()
            try await Task.sleep(for: .seconds(2))
            let exposure = ManualExposure(iso: 64, shutterDenominator: 125, auto: AutoSettings(), bias: 0)
            await session.setExposureMode(
                manual: true, exposure: exposure, kelvin: 5000, keepWhiteBalance: false, manualFocus: nil)
            try await Task.sleep(for: .seconds(2))
            return Rig(session: session, shots: shots, reader: reader)
        }

        private func shoot(_ session: CaptureSession, _ shots: Shots, setUp: () async -> Void = {}) async throws -> (
            iso: Int, denominator: Int
        ) {
            let before = await shots.found.count
            await setUp()
            await session.capturePhoto(
                StillFormat(fileType: .raw, aspect: .fourThree, look: .neutral), whiteBalance: .auto, flash: .off,
                requestedAt: CFAbsoluteTimeGetCurrent())
            for _ in 0..<60 where await shots.found.count == before { try await Task.sleep(for: .milliseconds(250)) }
            return try #require(await shots.found.last)
        }

        @Test(.enabled(if: onPhone, "needs a camera"))
        func aShotWhileSubjectFocusPausesKeepsTheDialledExposure() async throws {
            try await withRig { session, shots in
                let on = SubjectNeed(detecting: true, faceOutput: true)
                await session.setAnalysis(histogram: false, rgb: false, viewfinder: nil, subjects: on)
                try await Task.sleep(for: .seconds(2))

                let paused = SubjectNeed(detecting: false, faceOutput: true)  // what the shutter press asks for
                let shot = try await shoot(session, shots) {
                    await session.setAnalysis(histogram: false, rgb: false, viewfinder: nil, subjects: paused)
                }
                #expect(shot.iso == 64)
                #expect(shot.denominator == 125)
            }
        }

        @Test(.enabled(if: onPhone, "needs a camera"))
        func aShotRightAfterTheCameraIsReconfiguredWaitsAndKeepsTheDialledExposure() async throws {
            try await withRig { session, shots in
                let shot = try await shoot(session, shots) { await session.setFaceDetection(true) }
                #expect(shot.iso == 64)
                #expect(shot.denominator == 125)
            }
        }
    }
}
