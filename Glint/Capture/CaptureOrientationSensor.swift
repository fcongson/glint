import CoreMotion
import os

/// Keeps a `CaptureRotation` up to date from gravity, for the moment of capture. Runs only while the camera does,
/// at a low rate; `LevelSensor` and `PhoneMotionSensor` run only for their own features, so neither can be the
/// source. Device motion needs no permission. `onAngle` hears each change of the way the phone is held, on the
/// sensor's own queue.
final class CaptureOrientationSensor: @unchecked Sendable {
    private let motion = CMMotionManager()
    private let queue = OperationQueue()
    private let latest = OSAllocatedUnfairLock(initialState: CaptureRotation())
    private let onAngle: @Sendable (Double) -> Void
    private var isRunning = false  // only touched from `CaptureSession`, which is an actor

    init(onAngle: @escaping @Sendable (Double) -> Void) {
        self.onAngle = onAngle
        queue.name = "glint.capture-orientation"
        queue.maxConcurrentOperationCount = 1
    }

    /// The capture rotation now, or nil before the first reading (or with no motion hardware).
    var videoRotationAngle: Double? { latest.withLock { $0.videoRotationAngle } }

    func setRunning(_ running: Bool) {
        guard running != isRunning, motion.isDeviceMotionAvailable else { return }
        isRunning = running
        guard running else {
            motion.stopDeviceMotionUpdates()
            latest.withLock { $0 = CaptureRotation() }  // the phone may move while stopped
            return
        }
        motion.deviceMotionUpdateInterval = 1.0 / 10
        motion.startDeviceMotionUpdates(to: queue) { [latest, onAngle] data, _ in
            guard let gravity = data?.gravity else { return }
            let changed = latest.withLock { rotation -> Double? in
                rotation.update(gravityX: gravity.x, gravityY: gravity.y) ? rotation.videoRotationAngle : nil
            }
            if let changed { onAngle(changed) }
        }
    }
}
