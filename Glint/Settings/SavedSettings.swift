import Foundation

/// The settings Glint remembers between launches, like a camera keeping its dials and menu choices when it's
/// switched off. Saved when the app leaves the screen, loaded at launch.
///
/// Not kept: the lens and the focus position (Glint starts on the main lens with autofocus, so the first frame is
/// sharp), VIDEO's light (so it never comes on by itself), and anything that only lasts a session, like this
/// session's shots. Every field is optional when
/// decoding, so a setting added later starts at its default instead of discarding the rest.
struct SavedSettings: Codable, Equatable {
    var captureMode: CaptureMode?
    var fileType: PhotoFileType?
    var aspect: AspectRatio?
    var manual: Bool?
    var iso: Float?
    var shutterDenominator: Double?
    var whiteBalanceKelvin: Float?
    var hasManualWhiteBalance: Bool?
    var auto: AutoSettings?
    var exposureBias: Float?
    var videoFormat: VideoFormat?
    var isHistogramEnabled: Bool?
    var isPeakingEnabled: Bool?  // read from older saves only; `peakingShow` replaced it
    var peakingShow: PeakingShow?
    var peakingSensitivity: PeakingSensitivity?
    var peakingAppearance: PeakingAppearance?
    var peakingMode: PeakingMode?
    var isFocusAreasEnabled: Bool?
    var isZebraEnabled: Bool?
    var zebraLevel: ZebraLevel?
    var isMagnifierEnabled: Bool?
    var flash: FlashSetting?
    var histogramStyle: HistogramStyle?
    var isGridEnabled: Bool?
    var isLevelEnabled: Bool?
    var toolRow: ToolRowLayout?
    var minShutter: MinShutterSetting?
    var isSubjectFocusEnabled: Bool?
    var previewStyle: PreviewStyle?
    var look: String?  // a `Look` id; saved without one, it's Neutral

    /// When peaking is shown: the saved choice, or what an older save's on or off meant (on was In MF).
    var chosenPeakingShow: PeakingShow? { peakingShow ?? isPeakingEnabled.map { $0 ? .inMF : .off } }

    static let key = "settings"

    /// Whether going from `other` to these settings changes how the camera exposes: the mode, the values, or which
    /// of them the camera chooses.
    func changesExposure(from other: SavedSettings) -> Bool {
        manual != other.manual || iso != other.iso || shutterDenominator != other.shutterDenominator
            || whiteBalanceKelvin != other.whiteBalanceKelvin
            || hasManualWhiteBalance != other.hasManualWhiteBalance || auto != other.auto
            || exposureBias != other.exposureBias
    }

    static func load(from defaults: UserDefaults = SharedDefaults.store) -> SavedSettings? {
        guard let data = defaults.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(SavedSettings.self, from: data)
    }

    func save(to defaults: UserDefaults = SharedDefaults.store) {
        guard let data = try? JSONEncoder().encode(self) else { return }
        defaults.set(data, forKey: Self.key)
    }
}
