import SwiftUI

extension Color {
    fileprivate static let reviewCard = Color(white: 0.12)
}

/// Capture details above, the settings the photo was taken with below; each part is skipped when the metadata lacks it.
struct ReviewPhotoCard: View {
    let shot: Shot
    let angle: Angle  // only the settings row's items turn with the phone

    var body: some View {
        let info = shot.info
        VStack(alignment: .leading, spacing: 8) {
            if let date = info.capturedAt {
                Text(date.formatted(.dateTime.weekday(.wide).day().month(.abbreviated).year().hour().minute()))
                    .glintFont(size: 13, weight: .semibold)
                    .foregroundStyle(Color.white)
            }
            HStack {
                if let camera = info.cameraModel {
                    Text(camera).lineLimit(1).minimumScaleFactor(0.7)
                }
                Spacer()
                if let look = info.look {
                    Text(look.name.uppercased())
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2)
                        .background(Color.white.opacity(0.15), in: Capsule())
                        .accessibilityLabel("\(look.name) look")
                }
                Text(SettingsText.format(info.format))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2)
                    .background(Color.white.opacity(0.15), in: Capsule())
            }
            .glintFont(size: 12, weight: .medium)
            .foregroundStyle(Color.white)
            if let lens = info.lensModel {
                Text(lens).lineLimit(1).minimumScaleFactor(0.7)
            }
            if let detail = fileDetail(for: info) {
                Text(detail)
            }
            if let location = shot.location {
                Label(shot.place ?? SettingsText.coordinates(location.coordinate), systemImage: "location.fill")
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            settingsStrip(for: info)
        }
        .glintFont(size: 11)
        .foregroundStyle(Color.white.opacity(0.7))
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(Color.reviewCard, in: RoundedRectangle(cornerRadius: 14))
    }

    /// The settings the photo was taken with, side by side, each turned with the phone. In large text they take two
    /// lines rather than break or shrink a label.
    private func settingsStrip(for info: PhotoInfo) -> some View {
        let settings = rows(for: info)
        let half = (settings.count + 1) / 2
        return ViewThatFits(in: .horizontal) {
            settingsLine(settings)
            VStack(spacing: 8) {
                settingsLine(Array(settings.prefix(half)))
                settingsLine(Array(settings.dropFirst(half)))
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 4)
    }

    private func settingsLine(_ settings: [(label: String, value: String)]) -> some View {
        HStack(spacing: 14) {
            ForEach(settings, id: \.label) { row in
                VStack(spacing: 2) {
                    Text(row.label)
                        .glintFont(size: 9, weight: .medium)
                        .foregroundStyle(Color.white.opacity(0.6))
                    Text(row.value)
                        .glintFont(size: 14, weight: .semibold)
                        .foregroundStyle(Color.white)
                }
                .fixedSize()
                .rotationEffect(angle)
            }
        }
    }

    /// "12 MP • 3024 × 4032 • 3.1 MB", leaving out whatever isn't known.
    private func fileDetail(for info: PhotoInfo) -> String? {
        var parts: [String] = []
        if let w = info.pixelWidth, let h = info.pixelHeight {
            parts.append(SettingsText.megapixels(width: w, height: h))
            parts.append(SettingsText.dimensions(width: w, height: h))
        }
        if info.fileBytes > 0 { parts.append(SettingsText.fileSize(bytes: info.fileBytes)) }
        return parts.isEmpty ? nil : parts.joined(separator: " \u{2022} ")
    }

    /// Label/value pairs, skipping anything the photo's metadata didn't report.
    private func rows(for info: PhotoInfo) -> [(label: String, value: String)] {
        var rows: [(label: String, value: String)] = []
        if let iso = info.iso { rows.append(("ISO", "\(iso)")) }
        if let seconds = info.exposureSeconds { rows.append(("SHUTTER", SettingsText.shutter(seconds: seconds))) }
        if let f = info.fNumber { rows.append(("APERTURE", SettingsText.aperture(f))) }
        if let mm = info.focalLength35mm { rows.append(("FOCAL", "\(mm)mm")) }
        if let ev = info.exposureBias { rows.append(("EV", SettingsText.exposureBias(ev))) }
        if let whiteBalance = info.whiteBalance { rows.append(("WB", SettingsText.whiteBalance(whiteBalance))) }
        return rows
    }
}

/// A recording's date and details.
struct ReviewVideoCard: View {
    let info: VideoInfo

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let date = info.capturedAt {
                Text(date.formatted(.dateTime.weekday(.wide).day().month(.abbreviated).year().hour().minute()))
                    .glintFont(size: 13, weight: .semibold)
                    .foregroundStyle(Color.white)
            }
            HStack {
                Text(SettingsText.videoDetail(info))
                Spacer()
                if let codec = info.codec {
                    Text(codec)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2)
                        .background(Color.white.opacity(0.15), in: Capsule())
                        .foregroundStyle(Color.white)
                }
            }
        }
        .glintFont(size: 11, weight: .medium)
        .foregroundStyle(Color.white.opacity(0.7))
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(Color.reviewCard, in: RoundedRectangle(cornerRadius: 14))
    }
}
