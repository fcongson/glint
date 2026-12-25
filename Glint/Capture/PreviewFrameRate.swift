/// How many frames a second PHOTO's preview runs at. The frame rate is what a camera app's battery drain follows
/// (measured on an iPhone 12 Pro Max: 16.4% an hour at 30, 13.4% at 15, while the viewfinder aids made no clear
/// difference), so it's below the format's default of 30 even when nothing is wrong. VIDEO's is the recording's.
enum PreviewFrameRate {
    static let normal: Int32 = 24
    /// Under critical system pressure (`SystemPressure.reducesFrameRate`).
    static let reduced: Int32 = 15

    static func target(isReduced: Bool) -> Int32 { isReduced ? reduced : normal }
}
