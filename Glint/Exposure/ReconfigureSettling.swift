import Foundation

/// After the capture session is reconfigured (an output added or removed, a lens or mode change), a photo taken
/// at once is exposed by the camera's own auto exposure, whatever the device reports: measured on an iPhone 15 Pro,
/// a RAW shot at ISO 64 and 1/125 came out at ISO 80 and 1/527. A second later the same shot is exact. So a manual
/// exposure waits for the camera to settle.
enum ReconfigureSettling {
    static let seconds = 1.0

    /// How long to hold a shot, given how long ago the session was last reconfigured. Only a custom exposure needs
    /// it: where the camera chooses the exposure, there is nothing to ignore.
    static func delay(sinceReconfigured elapsed: Double, customExposure: Bool) -> Double {
        guard customExposure else { return 0 }
        return min(seconds, max(0, seconds - elapsed))
    }
}
