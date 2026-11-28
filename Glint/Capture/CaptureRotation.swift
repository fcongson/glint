import Foundation

/// Which way up the phone is held when a photo is taken or a recording starts, worked out from gravity as the
/// Camera app does. `RotationCoordinator` reads the system's device orientation, which the Lock Screen extension
/// (its interface is fixed to portrait) never receives, so it can't be trusted for the saved file.
///
/// Fed every gravity reading; remembers the last quarter turn. A phone lying too flat to say keeps it, and a change
/// needs the phone turned a little past the 45° between two quarter turns, so one held there doesn't flip.
struct CaptureRotation: Equatable, Sendable {
    /// Degrees past the halfway point before the quarter turn changes.
    static let hysteresis = 5.0

    /// Quarter turns clockwise from portrait (`Level.quarterTurns`), nil until there has been a reading to go on.
    private(set) var quarterTurns: Int?

    /// As `AVCaptureConnection.videoRotationAngle` for the back camera: 90 in portrait, 180 with the top of the
    /// phone to the right, 270 upside down, 0 with the top to the left.
    var videoRotationAngle: Double? {
        quarterTurns.map { Double((90 + 90 * $0) % 360) }
    }

    /// The angle to use: gravity's once there is a reading, else the rotation coordinator's, which only follows the
    /// system's device orientation (never leaving portrait in the Lock Screen camera).
    static func angle(gravity: Double?, coordinator: Double?) -> Double? {
        gravity ?? coordinator
    }

    /// Gravity in the device's axes, as `CMDeviceMotion.gravity` reports it. Whether the way the phone is held
    /// changed, which includes the first reading.
    @discardableResult
    mutating func update(gravityX x: Double, gravityY y: Double) -> Bool {
        guard let level = Level(gravityX: x, gravityY: y) else { return false }  // pointing up or down: keep it
        let before = quarterTurns
        guard let current = before else {
            quarterTurns = level.quarterTurns
            return true
        }
        var offset = (level.rotation - Double(current) * 90).truncatingRemainder(dividingBy: 360)
        if offset > 180 { offset -= 360 } else if offset < -180 { offset += 360 }
        if abs(offset) > 45 + Self.hysteresis { quarterTurns = level.quarterTurns }
        return quarterTurns != before
    }
}
