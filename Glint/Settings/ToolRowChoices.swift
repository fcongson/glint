import CoreGraphics

/// What a long press on a tool row chip offers when the control has more than two settings: the settings in order
/// and which one is current. Controls that only switch on and off have none.
struct ToolRowChoices: Equatable {
    struct Option: Equatable {
        let title: String
        let spoken: String
    }

    let control: ToolRowControl
    let options: [Option]
    let selected: Int

    init?(control: ToolRowControl, fileType: PhotoFileType, aspect: AspectRatio, look: Look, flash: FlashSetting) {
        self.control = control
        switch control {
        case .fileType:
            options = PhotoFileType.allCases.map {
                Option(title: SettingsText.fileType($0), spoken: SettingsText.fileType($0))
            }
            selected = PhotoFileType.allCases.firstIndex(of: fileType) ?? 0
        case .aspect:
            options = AspectRatio.allCases.map {
                Option(title: SettingsText.aspect($0), spoken: SettingsText.aspectSpoken($0))
            }
            selected = AspectRatio.allCases.firstIndex(of: aspect) ?? 0
        case .look:
            options = Look.all.map { Option(title: $0.name, spoken: "\($0.name), \($0.summary)") }
            selected = Look.all.firstIndex(of: look) ?? 0
        case .flash:
            options = FlashSetting.allCases.map { Option(title: $0.title, spoken: $0.title) }
            selected = FlashSetting.allCases.firstIndex(of: flash) ?? 0
        default:
            return nil
        }
    }

    /// The option under a touch `fraction` of the way along the track (0 at the left edge, 1 at the right), so each
    /// option owns an equal share of the width and a drag past either end picks the first or last.
    func index(atFraction fraction: CGFloat) -> Int {
        let clamped = min(max(fraction, 0), 1)
        return min(Int(clamped * CGFloat(options.count)), options.count - 1)
    }

    /// The option under a finger at `x` across the screen, for a slider drawn in `frame`; nil before the slider has
    /// been laid out.
    func index(atX x: CGFloat, in frame: CGRect) -> Int? {
        frame.width > 0 ? index(atFraction: (x - frame.minX) / frame.width) : nil
    }

    /// The option one step from the current one, for a swipe up or down with VoiceOver; nil at either end.
    func index(steppingBy step: Int) -> Int? {
        let i = selected + step
        return options.indices.contains(i) ? i : nil
    }
}
