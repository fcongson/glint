import SwiftUI

/// SET and the format on the left of the Dynamic Island, the meter on the right: like a camera's info display,
/// the format is a readout rather than a chip. Tapping it opens SET, where it's changed. While recording, the time
/// and microphone level take their place.
struct TopBar: View {
    let cam: CameraController
    let topPadding: CGFloat
    @Binding var showingSet: Bool

    var body: some View {
        HStack(spacing: 12) {
            if cam.isRecording {
                RecordingTimer(cam: cam)
            } else {
                Button {
                    toggleSet()
                } label: {
                    ChipLabel("SET")
                }
                .buttonStyle(ChipStyle(isOn: showingSet, outlined: true))
                .accessibilityLabel("Settings")
                .accessibilityValue(showingSet ? "Open" : "Closed")
                .accessibilityHint("The photo or video format, peaking and the zebra level")
                formatReadout
            }
            Spacer(minLength: 100)  // the Dynamic Island
            LiveExposureMeter(cam: cam)
        }
        .shownWhenReady(cam.isCameraReady)
        .padding(.horizontal, 16)
        .padding(.top, topPadding)
        .padding(.bottom, 10)
    }

    /// The photo or video format, as plain text.
    private var formatReadout: some View {
        let photo = cam.captureMode == .photo
        let file = SettingsText.fileType(cam.fileType)
        let format =
            photo
            ? "\(file) \(SettingsText.aspect(cam.appliedAspect))"  // always both, so the readout doesn't change shape
            : SettingsText.videoFormat(cam.videoFormat)
        // A flash mark after it while the flash will fire or the light is on, since SET is usually closed.
        let flash =
            photo
            ? cam.flash.available(hasFlash: cam.hasFlash)
            : (cam.isVideoLightOn && cam.hasVideoLight ? FlashSetting.on : .off)
        let title = format + flash.mark
        return Button {
            toggleSet(opening: .capture)
        } label: {
            VStack(alignment: .leading, spacing: 0) {
                Text(title)
                    .glintFont(size: 13, weight: .semibold)
                    .foregroundStyle(Color.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                if let look = cam.shownLook {
                    Text(look.name.uppercased())
                        .glintFont(size: 10, weight: .medium)
                        .foregroundStyle(Color.white.opacity(0.7))
                        .lineLimit(1)
                }
            }
            .frame(minHeight: 44)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(photo ? "Photo format" : "Video format")
        .accessibilityValue(
            (photo ? "\(file), \(SettingsText.aspectSpoken(cam.appliedAspect))" : format)
                + (cam.shownLook.map { ", \($0.name) look" } ?? "")
                + SettingsText.flashSpoken(flash, isVideo: !photo)
        )
        .accessibilityHint(
            photo
                ? "Opens Settings, where file type, aspect ratio, look and flash are"
                : "Opens Settings, where resolution, frame rate, codec, exposure lock and the light are")
    }

    /// The SET button opens SET on the page it was left on; the format readout opens it on PHOTO or VIDEO.
    private func toggleSet(opening page: SetPage? = nil) {
        if !showingSet { page?.remember() }
        withAnimation(.easeOut(duration: 0.15)) { showingSet.toggle() }
    }
}
