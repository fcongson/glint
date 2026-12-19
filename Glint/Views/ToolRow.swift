import SwiftUI

/// Under the picture, so nothing but the focus rail covers it: two slots · lenses · two slots. What's in the slots
/// is the user's (`ToolRowLayout`, changed in SET), differently for PHOTO and VIDEO. Every chip has the same dark
/// pill on or off, so it reads over any scene; an empty slot, or one whose control needs the GPU on a phone
/// without it, is blank space the size of a chip, so the rest stays where it was.
struct ToolRow: View {
    let cam: CameraController
    /// The chip whose slider is open, and a count of touches on it so a slider in use stays open.
    @State private var openControl: ToolRowControl?
    @State private var touches = 0
    @State private var sliderFrame = CGRect.zero
    @State private var rowFrame = CGRect.zero
    @State private var chipMidX: [ToolRowControl: CGFloat] = [:]
    /// How far the open slider sits from the row's left edge, and which option is in each of its slots.
    @State private var sliderLeading: CGFloat = 0
    @State private var sliderOrder: [Int] = []
    /// Where the finger was, across the screen, and which slot the current option was in, when the hold began.
    @State private var holdStart: (x: CGFloat, index: Int)?

    var body: some View {
        let slots = cam.toolRow.slots(for: cam.captureMode)
        HStack(spacing: 0) {
            HStack(spacing: 6) { ForEach(0..<2, id: \.self) { slot(slots[$0]) } }
            Spacer(minLength: 6)
            if cam.offeredLenses.count > 1 { lensPicker }
            Spacer(minLength: 6)
            HStack(spacing: 6) { ForEach(2..<4, id: \.self) { slot(slots[$0]) } }
        }
        .frame(height: 44)
        .padding(.horizontal, 10)
        .onGeometryChange(for: CGRect.self) {
            $0.frame(in: .global)
        } action: {
            rowFrame = $0
        }
        .overlay(alignment: .topLeading) { sliderView(in: slots) }
        .animation(.easeOut(duration: 0.15), value: openControl)
        .shownWhenReady(cam.isCameraReady)
    }

    @ViewBuilder
    private func slot(_ control: ToolRowControl?) -> some View {
        if let control, !control.needsGPU || cam.viewfinderRenderer != nil {
            ToolRowChip(control: control, cam: cam, openChoices: open, slideChoices: slide)
                .onGeometryChange(for: CGFloat.self) {
                    $0.frame(in: .global).midX
                } action: {
                    chipMidX[control] = $0
                }
        } else {
            Color.clear.frame(width: 40, height: 26).accessibilityHidden(true)
        }
    }

    /// Opens the slider with the current option right above the chip. Near either edge of the screen the options go
    /// round in a circle to keep it there.
    private func open(_ control: ToolRowControl) {
        guard let choices = cam.choices(for: control), let midX = chipMidX[control] else { return }
        let placement = choices.placement(
            fingerX: midX - rowFrame.minX, rowWidth: rowFrame.width, margin: 10, stopWidth: ToolRowSlider.stopWidth)
        sliderLeading = placement.leading
        sliderOrder = choices.arrangement(selectedAt: placement.slot)
        openControl = control
    }

    /// Above the row, with the current option over the chip it opened from where there's room. Closes itself a moment after the last touch, and when
    /// its chip leaves the row or can't change.
    @ViewBuilder
    private func sliderView(in slots: ToolRowLayout.Slots) -> some View {
        if let control = openControl, slots.contains(control),
            let choices = cam.choices(for: control), canChange(control)
        {
            ToolRowSlider(
                choices: choices, order: sliderOrder, onSelect: { cam.choose($0, for: control) },
                onTouch: { touches += 1 }
            )
            .offset(x: sliderLeading, y: -48)
            .onGeometryChange(for: CGRect.self) {
                $0.frame(in: .global)
            } action: {
                sliderFrame = $0
            }
            .transition(.opacity.combined(with: .scale(scale: 0.92, anchor: .bottom)))
            .task(id: touches) {
                try? await Task.sleep(for: .seconds(2.5))
                if !Task.isCancelled { openControl = nil }
            }
        }
    }

    /// A finger that stayed down after the long press, moving along the slider it opened. Lifting it closes the slider
    /// soon, instead of waiting out the idle timeout.
    private func slide(toX x: CGFloat?) {
        guard let x else {
            holdStart = nil
            Task {
                try? await Task.sleep(for: .milliseconds(250))
                openControl = nil
            }
            return
        }
        guard let control = openControl, let choices = cam.choices(for: control) else { return }
        let start = holdStart ?? (x: x, index: sliderOrder.firstIndex(of: choices.selected) ?? choices.selected)
        guard
            sliderOrder.count == choices.options.count,
            let slot = choices.index(
                from: start.index, slidingBy: x - start.x, stopWidth: sliderFrame.width / CGFloat(choices.options.count)
            )
        else { return }
        holdStart = start
        touches += 1
        if sliderOrder[slot] != choices.selected { cam.choose(sliderOrder[slot], for: control) }
    }

    private func canChange(_ control: ToolRowControl) -> Bool {
        switch control {
        case .aspect: cam.canChooseAspect
        case .flash: cam.hasFlash
        default: true
        }
    }

    /// The lenses as one segmented control.
    private var lensPicker: some View {
        HStack(spacing: 2) {
            ForEach(cam.offeredLenses) { lens in
                Button {
                    cam.switchLens(to: lens)
                } label: {
                    Text(lens.label)
                        .glintFont(size: 12, weight: .semibold)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .frame(minWidth: 32, minHeight: 30)
                        .padding(.horizontal, 2)
                }
                .buttonStyle(ChipStyle(isOn: cam.currentLensID == lens.id, plain: true))
                .accessibilityAddTraits(cam.currentLensID == lens.id ? .isSelected : [])
            }
        }
        .padding(2)
        .background(Color(white: 0.11), in: Capsule())
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Lens")
    }
}
