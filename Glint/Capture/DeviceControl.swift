import AVFoundation

extension CMTime {
    /// An exposure time in microseconds, fine enough that no shutter speed the camera offers is rounded.
    static func exposure(seconds: Double) -> CMTime { CMTime(seconds: seconds, preferredTimescale: 1_000_000) }
}

/// What exposure, white balance and focus settings mean for the camera device: which modes to set, what to clamp,
/// and what to leave alone. Every function expects the device already locked for configuration; `CaptureSession`
/// locks it, keeps the state these depend on, and reports what they return.
enum DeviceControl {
    /// White balance locked at what auto had chosen, for the controller to show.
    struct SeededWhiteBalance: Equatable {
        let kelvin: Float
        let tint: Float
    }

    /// AUTO, or MANUAL with `auto` handing some settings back to the camera. Returns the white balance that was
    /// locked from auto's, if that's what happened (`whiteBalance.keep` false), so the ruler can show it. Focus is
    /// set separately (`lockFocus`).
    static func applyModes(
        _ d: some CameraDevice, manual: Bool, exposure: ManualExposure, whiteBalance: ManualWhiteBalance
    ) -> SeededWhiteBalance? {
        guard manual else {
            if d.isExposureModeSupported(.continuousAutoExposure) { d.exposureMode = .continuousAutoExposure }
            if d.isWhiteBalanceModeSupported(.continuousAutoWhiteBalance) {
                d.whiteBalanceMode = .continuousAutoWhiteBalance
            }
            applyBias(d, 0)
            return nil
        }
        let auto = exposure.auto
        // The camera uses compensation only when it's set in an auto mode: set in custom mode, it moves the meter
        // alone. Carried from auto into custom it counts twice, so it's cleared first; either way it's set after.
        if auto.isProgram {
            if d.isExposureModeSupported(.continuousAutoExposure) { d.exposureMode = .continuousAutoExposure }
            applyBias(d, exposure.bias)
        } else {
            if d.exposureMode != .custom { applyBias(d, 0) }
            if d.isExposureModeSupported(.custom) {  // setExposureModeCustom raises if unsupported
                // The setting on auto starts from where the camera has it now; the meter corrects it from there.
                let (duration, iso) = customExposure(d, exposure)
                d.setExposureModeCustom(duration: duration, iso: iso, completionHandler: nil)
            }
            applyBias(d, auto.usesCompensation ? exposure.bias : 0)
        }
        return applyWhiteBalanceMode(d, auto: auto.whiteBalance, whiteBalance)
    }

    /// The duration and ISO for a custom exposure: the manual values clamped to the lens, or for a setting on
    /// auto, the camera's current one.
    static func customExposure(_ d: some CameraDevice, _ exposure: ManualExposure) -> (CMTime, Float) {
        let duration =
            exposure.auto.shutter
            ? AVCaptureDevice.currentExposureDuration : clampedDuration(d, exposure.shutterDenominator)
        let iso = exposure.auto.iso ? AVCaptureDevice.currentISO : clampedISO(d, exposure.iso)
        return (duration, iso)
    }

    private static func applyWhiteBalanceMode(
        _ d: some CameraDevice, auto: Bool, _ whiteBalance: ManualWhiteBalance
    ) -> SeededWhiteBalance? {
        if auto {
            if d.isWhiteBalanceModeSupported(.continuousAutoWhiteBalance) {
                d.whiteBalanceMode = .continuousAutoWhiteBalance
            }
            return nil
        }
        guard d.isWhiteBalanceModeSupported(.locked) else { return nil }
        if whiteBalance.keep {
            d.setWhiteBalanceModeLocked(
                with: gains(d, kelvin: whiteBalance.kelvin, tint: whiteBalance.tint), completionHandler: nil)
            return nil
        }
        // Lock auto's exact gains. The ruler shows the nearest stop, which is display only until the user
        // changes it.
        guard let gains = usableGains(d) else { return nil }
        let values = d.temperatureAndTintValues(for: gains)
        d.setWhiteBalanceModeLocked(with: gains, completionHandler: nil)
        return SeededWhiteBalance(
            kelvin: ExposureScale.nearest(values.temperature, in: ExposureScale.whiteBalanceKelvins),
            tint: values.tint)
    }

    /// The camera's current gains, or nil while they're outside what it accepts, as they briefly are after a lens
    /// switch. Converting them to a temperature raises an exception that ends the app.
    static func usableGains(_ d: some CameraDevice) -> AVCaptureDevice.WhiteBalanceGains? {
        let g = d.deviceWhiteBalanceGains
        let range = 1...d.maxWhiteBalanceGain
        return [g.redGain, g.greenGain, g.blueGain].allSatisfy(range.contains) ? g : nil
    }

    /// The gains for a temperature and tint, clamped to what the device accepts (it raises otherwise).
    static func gains(_ d: some CameraDevice, kelvin: Float, tint: Float) -> AVCaptureDevice.WhiteBalanceGains {
        let values = AVCaptureDevice.WhiteBalanceTemperatureAndTintValues(temperature: kelvin, tint: tint)
        var g = d.deviceWhiteBalanceGains(for: values)
        let m = d.maxWhiteBalanceGain
        g.redGain = min(max(g.redGain, 1), m)
        g.greenGain = min(max(g.greenGain, 1), m)
        g.blueGain = min(max(g.blueGain, 1), m)
        return g
    }

    /// Exposure compensation, clamped to what the lens allows. Sent even if the device already reports it: the
    /// device reports a change late, so what it says may be the value before last.
    static func applyBias(_ d: some CameraDevice, _ bias: Float) {
        let clamped = min(max(bias, d.minExposureTargetBias), d.maxExposureTargetBias)
        d.setExposureTargetBias(clamped, completionHandler: nil)
    }

    /// The `activeMaxExposureDuration` for a ceiling in seconds, within the format's range (the device raises
    /// otherwise); nil is no limit.
    static func shutterCeilingTarget(_ d: some CameraDevice, seconds: Double?) -> CMTime {
        guard let seconds else { return .invalid }
        let want = CMTime.exposure(seconds: seconds)
        return CMTimeMaximum(d.minExposureDuration, CMTimeMinimum(d.maxExposureDuration, want))
    }

    /// Whether the device has something other than that ceiling, so it's worth locking it to set.
    static func needsShutterCeiling(_ d: some CameraDevice, seconds: Double?) -> Bool {
        let target = shutterCeilingTarget(d, seconds: seconds)
        let current = d.activeMaxExposureDuration
        return current.isValid != target.isValid || (target.isValid && CMTimeCompare(current, target) != 0)
    }

    /// Limits the longest exposure auto exposure may choose, or with nil puts back the default.
    static func applyShutterCeiling(_ d: some CameraDevice, seconds: Double?) {
        if needsShutterCeiling(d, seconds: seconds) {
            d.activeMaxExposureDuration = shutterCeilingTarget(d, seconds: seconds)
        }
    }

    static func clampedDuration(_ d: some CameraDevice, _ denominator: Double) -> CMTime {
        let want = CMTime.exposure(seconds: 1.0 / denominator)
        return CMTimeMaximum(d.minExposureDuration, CMTimeMinimum(d.maxExposureDuration, want))
    }

    static func clampedISO(_ d: some CameraDevice, _ iso: Float) -> Float {
        min(max(iso, d.minISO), d.maxISO)
    }

    // MARK: Focus

    /// Locks the lens at `position`, or with nil (or a lens that can't) returns to continuous autofocus. Returns
    /// the position it's locked at, if any.
    @discardableResult
    static func lockFocus(_ d: some CameraDevice, at position: Float?) -> Float? {
        guard let position, d.isLockingFocusWithCustomLensPositionSupported else {
            if d.isFocusModeSupported(.continuousAutoFocus) { d.focusMode = .continuousAutoFocus }
            return nil
        }
        d.isSubjectAreaChangeMonitoringEnabled = false
        d.setFocusModeLocked(lensPosition: FocusScale.clamp(position), completionHandler: nil)
        return position
    }

    /// Tap to focus: one autofocus pass at `point`, and in auto exposure one metering there too. A scene change
    /// afterwards is watched for, to hand back to continuous autofocus (`resumeContinuous`).
    static func focusOnce(_ d: some CameraDevice, at point: CGPoint) {
        if d.isFocusPointOfInterestSupported, d.isFocusModeSupported(.autoFocus) {
            d.focusPointOfInterest = point
            d.focusMode = .autoFocus
        }
        if d.exposureMode != .custom, d.isExposurePointOfInterestSupported, d.isExposureModeSupported(.autoExpose) {
            d.exposurePointOfInterest = point
            d.exposureMode = .autoExpose
        }
        d.isSubjectAreaChangeMonitoringEnabled = true
    }

    /// A long press: focus and meter once at `point`, then hold. A setting made by hand (custom exposure) is left
    /// alone. Returns true when the device has no meter-once mode, so exposure was left continuous and has to be
    /// locked by the caller once it has settled.
    static func hold(_ d: some CameraDevice, at point: CGPoint, focus: Bool, exposure: Bool) -> Bool {
        var lockExposureLater = false
        if focus, d.isFocusModeSupported(.autoFocus) {
            if d.isFocusPointOfInterestSupported { d.focusPointOfInterest = point }
            d.focusMode = .autoFocus  // one pass, and the lens stays where it lands
        }
        if exposure, d.exposureMode != .custom {
            if d.isExposurePointOfInterestSupported { d.exposurePointOfInterest = point }
            if d.isExposureModeSupported(.autoExpose) {
                d.exposureMode = .autoExpose  // meters once, then locks itself
            } else if d.isExposureModeSupported(.continuousAutoExposure), d.isExposureModeSupported(.locked) {
                d.exposureMode = .continuousAutoExposure
                lockExposureLater = true
            }
        }
        d.isSubjectAreaChangeMonitoringEnabled = false  // a changing scene mustn't hand control back
        return lockExposureLater
    }

    static let center = CGPoint(x: 0.5, y: 0.5)

    /// Continuous autofocus on the subject (`point`), and in AUTO and program auto exposure too. Only while that
    /// focus or exposure is continuous: a tap's single pass, a long press's lock and a lens held by hand are
    /// left alone, and so is exposure that isn't the camera's to choose. Only writes what changed.
    static func followSubject(_ d: some CameraDevice, at point: CGPoint, focus: Bool, exposure: Bool) {
        if focus, d.focusMode == .continuousAutoFocus, d.isFocusPointOfInterestSupported,
            d.focusPointOfInterest != point
        {
            d.focusPointOfInterest = point
        }
        if exposure, d.exposureMode == .continuousAutoExposure, d.isExposurePointOfInterestSupported,
            d.exposurePointOfInterest != point
        {
            d.exposurePointOfInterest = point
        }
    }

    /// The scene changed after a tap: back to continuous autofocus, and auto exposure, at `point`: the subject
    /// if there is one, otherwise the centre. Manual focus and custom exposure are left as they are.
    static func resumeContinuous(
        _ d: some CameraDevice, manualFocus: Bool, at point: CGPoint = center, exposure: Bool = true
    ) {
        if !manualFocus, d.isFocusPointOfInterestSupported, d.isFocusModeSupported(.continuousAutoFocus) {
            d.focusPointOfInterest = point
            d.focusMode = .continuousAutoFocus
        }
        if exposure, d.exposureMode != .custom, d.isExposurePointOfInterestSupported,
            d.isExposureModeSupported(.continuousAutoExposure)
        {
            d.exposurePointOfInterest = point
            d.exposureMode = .continuousAutoExposure
        }
        d.isSubjectAreaChangeMonitoringEnabled = false
    }
}

/// The manual exposure settings, as `CaptureSession` applies them.
struct ManualExposure: Sendable {
    var iso: Float
    var shutterDenominator: Double
    var auto: AutoSettings
    var bias: Float
}

/// The manual white balance: `keep` re-applies `kelvin` (after a lens switch) instead of locking auto's.
struct ManualWhiteBalance {
    var kelvin: Float
    var tint: Float
    var keep: Bool
}
