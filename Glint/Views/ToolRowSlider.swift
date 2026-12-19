import SwiftUI

/// The slider a long press on a tool row chip opens above the row: one stop per setting, with the current one
/// under an amber thumb. Touching or dragging along it picks the nearest stop straight away; the caller closes it
/// after a quiet moment.
struct ToolRowSlider: View {
    let choices: ToolRowChoices
    /// Which option is in each slot, left to right.
    let order: [Int]
    let onSelect: (Int) -> Void
    /// Called on every touch, so the caller can keep the slider open while it's being used.
    let onTouch: () -> Void

    static let stopWidth: CGFloat = 58
    private var stopWidth: CGFloat { Self.stopWidth }
    private let height: CGFloat = 40

    private var selectedSlot: Int { order.firstIndex(of: choices.selected) ?? choices.selected }

    var body: some View {
        let count = choices.options.count, width = stopWidth * CGFloat(count)
        ZStack(alignment: .leading) {
            Capsule()
                .fill(Color.amber)
                .frame(width: stopWidth - 4, height: height - 4)
                .offset(x: stopWidth * CGFloat(selectedSlot) + 2)
            HStack(spacing: 0) {
                ForEach(order, id: \.self) { i in
                    Text(choices.options[i].title)
                        .glintFont(size: 12, weight: .semibold)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                        .foregroundStyle(i == choices.selected ? Color.black : Color.white)
                        .frame(width: stopWidth, height: height)
                }
            }
        }
        .frame(width: width, height: height)
        .background(Color(white: 0.11).opacity(0.95), in: Capsule())
        .contentShape(Capsule())
        .gesture(
            DragGesture(minimumDistance: 0).onChanged { drag in
                onTouch()
                let i = order[choices.index(atFraction: drag.location.x / width)]
                if i != choices.selected { onSelect(i) }
            }
        )
        .animation(.easeOut(duration: 0.12), value: choices.selected)
        .sensoryFeedback(.selection, trigger: choices.selected)
        .accessibilityElement(children: .ignore)
        .accessibilityIdentifier("toolRowSlider")
        .accessibilityLabel(choices.control.name)
        .accessibilityValue(choices.options[choices.selected].spoken)
    }
}

#Preview("Aspect slider") {
    @Previewable @State var aspect = AspectRatio.threeTwo
    Group {
        if let choices = ToolRowChoices(
            control: .aspect, fileType: .heic, aspect: aspect,
            looks: LookSelection(selected: .standard, choices: Look.builtIn), flash: .off)
        {
            ToolRowSlider(
                choices: choices, order: Array(choices.options.indices),
                onSelect: { aspect = AspectRatio.allCases[$0] },
                onTouch: {})
        }
    }
    .padding(40)
    .background(Color.black)
}
