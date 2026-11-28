import Foundation
import Testing

@testable import Glint

@Suite("Capture rotation")
struct CaptureRotationTests {
    /// Gravity with the phone turned clockwise by `degrees` from upright portrait, as `LevelTests` does.
    private func rotation(after turns: [Double], from start: CaptureRotation = CaptureRotation()) -> CaptureRotation {
        var rotation = start
        for degrees in turns {
            let radians = degrees * .pi / 180
            rotation.update(gravityX: sin(radians), gravityY: -cos(radians))
        }
        return rotation
    }

    @Test func nothingIsKnownBeforeTheFirstReading() {
        #expect(CaptureRotation().videoRotationAngle == nil)
    }

    @Test func eachWayTheCameraIsHeldGivesItsVideoRotationAngle() {
        #expect(rotation(after: [0]).videoRotationAngle == 90)  // portrait
        #expect(rotation(after: [90]).videoRotationAngle == 180)  // top of the phone to the right
        #expect(rotation(after: [180]).videoRotationAngle == 270)  // upside down
        #expect(rotation(after: [-90]).videoRotationAngle == 0)  // top of the phone to the left
    }

    @Test func aSlightTiltStillGivesTheNearestWay() {
        #expect(rotation(after: [20]).videoRotationAngle == 90)
        #expect(rotation(after: [70]).videoRotationAngle == 180)
        #expect(rotation(after: [-110]).videoRotationAngle == 0)
        #expect(rotation(after: [200]).videoRotationAngle == 270)
    }

    @Test func aPhoneLyingFlatKeepsTheLastWay() {
        var landscape = rotation(after: [90])
        landscape.update(gravityX: 0, gravityY: 0)  // face up
        #expect(landscape.videoRotationAngle == 180)
        landscape.update(gravityX: 0.1, gravityY: -0.05)  // nearly face down
        #expect(landscape.videoRotationAngle == 180)
    }

    @Test func aFlatPhoneWithNoHistoryIsStillUnknown() {
        var flat = CaptureRotation()
        flat.update(gravityX: 0, gravityY: 0)
        #expect(flat.videoRotationAngle == nil)
    }

    @Test func changingNeedsTurningPastTheBoundaryByTheHysteresis() {
        let margin = CaptureRotation.hysteresis
        #expect(rotation(after: [0, 45 + margin - 1]).videoRotationAngle == 90)  // past 45, not far enough
        #expect(rotation(after: [0, 45 + margin + 1]).videoRotationAngle == 180)
        #expect(rotation(after: [0, -(45 + margin - 1)]).videoRotationAngle == 90)
        #expect(rotation(after: [0, -(45 + margin + 1)]).videoRotationAngle == 0)
    }

    @Test func heldNearABoundaryDoesNotFlip() {
        let wobble: [Double] = [0, 47, 44, 48, 43, 46, 49]
        #expect(rotation(after: wobble).videoRotationAngle == 90)
        let landscape = rotation(after: [90, 47, 44, 48, 43, 46, 49])
        #expect(landscape.videoRotationAngle == 180)
    }

    @Test func turningBackNeedsTheSameMarginOnTheWayBack() {
        let margin = CaptureRotation.hysteresis
        let turned = rotation(after: [0, 45 + margin + 1])
        #expect(rotation(after: [45 + margin - 1], from: turned).videoRotationAngle == 180)
        #expect(rotation(after: [45 - margin - 1], from: turned).videoRotationAngle == 90)
    }

    @Test func theBoundariesWrapAroundUpsideDown() {
        let margin = CaptureRotation.hysteresis
        let upsideDown = rotation(after: [180])
        // Past ±135° is the way to the neighbours, which for the left one is across the ±180° seam.
        #expect(rotation(after: [-(135 - margin - 1)], from: upsideDown).videoRotationAngle == 0)
        #expect(rotation(after: [-(135 - margin + 1)], from: upsideDown).videoRotationAngle == 270)
        #expect(rotation(after: [135 - margin - 1], from: upsideDown).videoRotationAngle == 180)
        #expect(rotation(after: [135 - margin + 1], from: upsideDown).videoRotationAngle == 270)
        #expect(rotation(after: [-170, 175, -178], from: upsideDown).videoRotationAngle == 270)
    }

    @Test func updateSaysWhetherTheWayTheCameraIsHeldChanged() {
        var rotation = CaptureRotation()
        let first = rotation.update(gravityX: 0, gravityY: -1)
        let tilted = rotation.update(gravityX: 0.1, gravityY: -1)
        let flat = rotation.update(gravityX: 0, gravityY: 0)
        let landscape = rotation.update(gravityX: 1, gravityY: 0)
        #expect(first)  // the first reading
        #expect(!tilted)  // a little tilt
        #expect(!flat)
        #expect(landscape)
        #expect(rotation.videoRotationAngle == 180)
    }

    @Test func gravityIsUsedOnceThereIsAReadingAndTheCoordinatorBefore() {
        // The Lock Screen's coordinator says portrait (90) whatever the phone is doing.
        #expect(CaptureRotation.angle(gravity: 180, coordinator: 90) == 180)
        #expect(CaptureRotation.angle(gravity: 0, coordinator: 90) == 0)
        #expect(CaptureRotation.angle(gravity: nil, coordinator: 90) == 90)
        #expect(CaptureRotation.angle(gravity: 270, coordinator: nil) == 270)
        #expect(CaptureRotation.angle(gravity: nil, coordinator: nil) == nil)
    }
}
