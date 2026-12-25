/// The screens that hide the viewfinder and so pause the camera. More than one can be up (review opened over the
/// looks list), and the camera stays off until the last has gone.
struct CameraCovers: Equatable {
    enum Screen {
        case review
        case looks  // SET's looks list, with the import sheet it opens
    }

    private var shown: Set<Screen> = []

    var isCovered: Bool { !shown.isEmpty }

    mutating func set(_ screen: Screen, isShown: Bool) {
        if isShown { shown.insert(screen) } else { shown.remove(screen) }
    }
}
