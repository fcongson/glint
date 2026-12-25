import CoreGraphics

/// A swipe on a photo in review that opens or closes its details.
enum ReviewSwipe: Equatable {
    case up
    case down

    /// How far a finger must travel, in points, and how much further up or down than across, so paging between photos
    /// doesn't count.
    static let distance: CGFloat = 50
    static let steepness: CGFloat = 1.5

    init?(translation: CGSize) {
        let rise = abs(translation.height)
        guard rise >= Self.distance, rise >= abs(translation.width) * Self.steepness else { return nil }
        self = translation.height < 0 ? .up : .down
    }

    var showsDetails: Bool { self == .up }
}
