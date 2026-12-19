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

    init?(
        control: ToolRowControl, fileType: PhotoFileType, aspect: AspectRatio, looks: LookSelection, flash: FlashSetting
    ) {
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
            options = looks.choices.map { Option(title: $0.name, spoken: "\($0.name), \($0.summary)") }
            selected = looks.choices.firstIndex(of: looks.selected) ?? 0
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

    /// Where a slider of equal `stopWidth` stops goes so the current option is right under a finger at `fingerX`
    /// (measured from the row's left edge), with `margin` kept clear of both edges of a row `rowWidth` wide: how far
    /// the slider sits from the left edge, and the slot under the finger. That is the current option's own slot unless
    /// the slider had to be pushed in from an edge, then the slot the finger ended up over.
    func placement(fingerX: CGFloat, rowWidth: CGFloat, margin: CGFloat, stopWidth: CGFloat) -> (
        slot: Int, leading: CGFloat
    ) {
        let furthest = max(rowWidth - margin - stopWidth * CGFloat(options.count), margin)
        let leading = min(max(fingerX - stopWidth * (CGFloat(selected) + 0.5), margin), furthest)
        let slot = min(max(Int(((fingerX - leading) / stopWidth).rounded(.down)), 0), options.count - 1)
        return (slot, leading)
    }

    /// Which option goes in each slot when the current one is in `slot`: the others follow it round in a circle, so
    /// a slider pushed against an edge still has the neighbours on the sides they were on.
    func arrangement(selectedAt slot: Int) -> [Int] {
        let count = options.count
        return (0..<count).map { ((selected - slot + $0) % count + count) % count }
    }

    /// The slot a finger lands on after sliding `distance` from where it was when the long press opened the slider,
    /// counting from the slot `start` that the current option was in then, for stops `stopWidth` wide. The finger
    /// starts over the chip, not the slider, so lifting without moving keeps the setting, and moving left goes to the
    /// one on the left. nil before the slider has been laid out.
    func index(from start: Int, slidingBy distance: CGFloat, stopWidth: CGFloat) -> Int? {
        guard stopWidth > 0 else { return nil }
        return min(max(start + Int((distance / stopWidth).rounded()), 0), options.count - 1)
    }

    /// The option one step from the current one, for a swipe up or down with VoiceOver; nil at either end.
    func index(steppingBy step: Int) -> Int? {
        let i = selected + step
        return options.indices.contains(i) ? i : nil
    }
}
