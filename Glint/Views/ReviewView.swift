import AVKit
import SwiftUI

/// Full-screen photo review; tap anywhere to close. In the app it pages through every photo Glint has saved; in the
/// Lock Screen camera, only the ones taken in that session.
struct ReviewView: View {
    let angle: Angle  // device rotation; the screen stays portrait, so the image turns instead
    /// Deletes a photo and says whether it's gone. Nil where photos can't be deleted (the Lock Screen camera).
    let onDelete: ((ReviewEntry) async -> Bool)?
    @State private var entries: [ReviewEntry]
    @State private var selection: String?
    /// The photos on pages that are on or near the screen, for the details (see `ReviewPage`).
    @State private var loaded: [String: Shot] = [:]
    @State private var loadedVideos: [String: VideoInfo] = [:]
    @State private var isDeleting = false
    /// Stays as set while swiping between photos; review opens with the photo alone.
    @State private var showingDetails = false
    @Environment(\.dismiss) private var dismiss

    init(entries: [ReviewEntry], angle: Angle, onDelete: ((ReviewEntry) async -> Bool)? = nil) {
        self.angle = angle
        self.onDelete = onDelete
        _entries = State(initialValue: entries)
        _selection = State(initialValue: entries.last?.id)  // open on the newest photo
    }

    private var currentEntry: ReviewEntry? { entries.first { $0.id == selection } }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
                .onTapGesture { dismiss() }
                .accessibilityHidden(true)  // the "Back to camera" button is the accessible way out
            // The details take their own room under the photo, never a place on top of it.
            VStack(spacing: 0) {
                pages
                    .ignoresSafeArea(edges: showingDetails ? .top : .all)
                if showingDetails { details }
            }
            .animation(.easeInOut(duration: 0.3), value: showingDetails)
            // Explicit way back to the camera, and the way to delete; the icons turn with the device like the other
            // controls.
            VStack {
                HStack {
                    roundButton("xmark", label: "Back to camera") { dismiss() }
                    Spacer()
                    roundButton(
                        showingDetails ? "info.circle.fill" : "info.circle",
                        label: showingDetails ? "Hide details" : "Show details"
                    ) { showingDetails.toggle() }
                    if onDelete != nil, currentEntry?.canDelete == true {
                        roundButton("trash", label: currentEntry?.isVideo == true ? "Delete video" : "Delete photo") {
                            Task { await deleteCurrent() }
                        }
                        .disabled(isDeleting)
                    }
                }
                Spacer()
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
        }
        .accessibilityAction(.escape) { dismiss() }  // two-finger scrub closes the review
    }

    /// Swipe sideways to move between photos.
    private var pages: some View {
        TabView(selection: $selection) {
            ForEach(entries) { entry in
                Group {
                    if entry.isVideo {
                        VideoReviewPage(
                            entry: entry, isCurrent: selection == entry.id,
                            onLoaded: { loadedVideos[entry.id] = $0 }, onUnloaded: { loadedVideos[entry.id] = nil })
                    } else {
                        ReviewPage(
                            entry: entry, angle: angle, onTap: { dismiss() },
                            onSwipe: { showingDetails = $0.showsDetails },
                            onLoaded: { loaded[entry.id] = $0 }, onUnloaded: { loaded[entry.id] = nil }
                        )
                    }
                }
                .tag(Optional(entry.id))
            }
        }
        .tabViewStyle(.page(indexDisplayMode: .never))
    }

    /// As tall as it needs, up to half the screen, then it scrolls: large text mustn't push the photo away.
    @ViewBuilder private var details: some View {
        if let selection, let video = loadedVideos[selection] {
            fitted(ReviewVideoCard(info: video))
        } else if let selection, let shot = loaded[selection] {
            fitted(ReviewPhotoCard(shot: shot, angle: angle))
        }
    }

    private func fitted(_ card: some View) -> some View {
        let padded = card.accessibilityElement(children: .combine).padding(.horizontal, 16).padding(.vertical, 8)
        return ViewThatFits(in: .vertical) {
            padded
            ScrollView { padded }
        }
        .transition(.move(edge: .bottom))
    }

    private func roundButton(_ symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Color.white)
                .frame(width: 44, height: 44)
                .background(Color.white.opacity(0.15), in: Circle())
                .rotationEffect(angle)
                .animation(.easeInOut(duration: 0.3), value: angle)
        }
        .accessibilityLabel(label)
    }

    /// iOS asks to confirm the deletion itself; if that's declined, nothing changes here. Afterwards review moves to
    /// the next photo, or the one before if that was the last, and closes when none are left.
    private func deleteCurrent() async {
        guard let onDelete, !isDeleting, let entry = currentEntry,
            let index = entries.firstIndex(where: { $0.id == entry.id })
        else { return }
        isDeleting = true
        defer { isDeleting = false }
        guard await onDelete(entry) else { return }
        let next = ReviewPlan.selection(afterDeletingAt: index, of: entries.count)
        entries.remove(at: index)
        loaded[entry.id] = nil
        if let next { selection = entries[next].id } else { dismiss() }
    }
}

/// One photo in review. Shots keep their review image compressed, so the page decodes it when it comes on screen
/// (showing the thumbnail for the moment that takes) and lets it go when it leaves: only the pages near the one
/// you're looking at hold a full bitmap. A photo from the library is fetched when its page comes on screen too.
private struct ReviewPage: View {
    let entry: ReviewEntry
    let angle: Angle
    let onTap: () -> Void
    let onSwipe: (ReviewSwipe) -> Void
    let onLoaded: (Shot) -> Void
    let onUnloaded: () -> Void
    @State private var shot: Shot?
    @State private var image: UIImage?
    @State private var fullResolution: UIImage?
    @State private var isLoadingFullResolution = false
    @State private var isZoomed = false

    var body: some View {
        GeometryReader { geo in
            // At a quarter turn the image's width runs along the screen's height, so swap the box before rotating.
            let box = angle.isQuarterTurn ? CGSize(width: geo.size.height, height: geo.size.width) : geo.size
            Group {
                if let shown = fullResolution ?? image ?? shot?.thumbnail {
                    ZoomableImage(
                        image: shown, fullLongSide: fullLongSide, onTap: onTap,
                        onZoomChange: { zoomed in
                            isZoomed = zoomed
                            if zoomed { Task { await loadFullResolution() } }
                        })
                } else {
                    ProgressView().tint(.white)
                }
            }
            .frame(width: box.width, height: box.height)
            .rotationEffect(angle)
            .position(x: geo.size.width / 2, y: geo.size.height / 2)
            .accessibilityLabel("Photo")
            .accessibilityValue(isZoomed ? "Zoomed in" : "Fits the screen")
        }
        .animation(.easeInOut(duration: 0.3), value: angle)
        // In screen terms, however the phone is held: across the screen is how you page. Zoomed, a drag pans.
        .simultaneousGesture(
            DragGesture(minimumDistance: 20).onEnded { drag in
                if let swipe = ReviewSwipe(translation: drag.translation) { onSwipe(swipe) }
            },
            including: isZoomed ? .subviews : .all
        )
        .task { await load() }
        .onDisappear {
            image = nil
            fullResolution = nil
            shot = nil
            onUnloaded()
        }
    }

    /// The photo's longest side in pixels, when `entry` can supply it at that size.
    private var fullLongSide: CGFloat? {
        guard entry.loadFullResolution != nil, let w = shot?.info.pixelWidth, let h = shot?.info.pixelHeight else {
            return nil
        }
        return CGFloat(max(w, h))
    }

    /// Zooming in is when a photo's pixels matter, so the full-resolution image is fetched then, and let go with the
    /// page.
    private func loadFullResolution() async {
        guard fullResolution == nil, !isLoadingFullResolution, let load = entry.loadFullResolution else { return }
        isLoadingFullResolution = true
        defer { isLoadingFullResolution = false }
        fullResolution = await load()
    }

    private func load() async {
        guard shot == nil, var loaded = await entry.load() else { return }
        shot = loaded
        onLoaded(loaded)
        image =
            if let prepared = loaded.preparedImage { prepared } else {
                await UIImage(data: loaded.imageData)?.byPreparingForDisplay()
            }
        if entry.needsPlace, loaded.place == nil, let location = loaded.location,
            let place = await LocationProvider.placeName(for: location)
        {
            loaded.place = place
            onLoaded(loaded)
        }
    }
}

/// One recording in review: its first frame while it loads, then a player with the system's controls. It starts
/// paused, and pauses again when you swipe away; the player is let go with the page.
private struct VideoReviewPage: View {
    let entry: ReviewEntry
    let isCurrent: Bool
    let onLoaded: (VideoInfo) -> Void
    let onUnloaded: () -> Void
    @State private var video: ReviewVideo?
    @State private var player: AVPlayer?
    @State private var isPlaying = false
    @State private var playbackObservation: NSKeyValueObservation?

    var body: some View {
        ZStack {
            if let player {
                VideoPlayer(player: player)
            } else if let poster = video?.poster {
                Image(uiImage: poster).resizable().scaledToFit()
            } else {
                ProgressView().tint(.white)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("video-page")
        .accessibilityValue(isPlaying ? "Playing" : "Paused")
        .task { await load() }
        .onChange(of: isCurrent) { if !isCurrent { player?.pause() } }
        .onDisappear {
            player?.pause()
            playbackObservation = nil
            player = nil
            video = nil
            onUnloaded()
        }
    }

    private func load() async {
        guard video == nil, let load = entry.loadVideo, let loaded = await load() else { return }
        video = loaded
        onLoaded(loaded.info)
        // Playback should sound whatever the ring switch says, like Photos'. Off the main thread: the call can block
        // while the audio system is busy, which is a hang risk there.
        await Task.detached { try? AVAudioSession.sharedInstance().setCategory(.playback) }.value
        let player = AVPlayer(playerItem: AVPlayerItem(asset: loaded.asset))
        playbackObservation = player.observe(\.timeControlStatus, options: [.new]) { player, _ in
            Task { @MainActor in isPlaying = player.timeControlStatus != .paused }
        }
        self.player = player
    }
}
