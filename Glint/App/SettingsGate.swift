import SwiftUI
import os

/// Holds back the camera screen until the other copy's settings are in, so the camera starts with them. A camera
/// has to open, so it doesn't wait long: settings that come late are taken up the next time the screen is active.
struct SettingsGate<Content: View>: View {
    private static var longestWait: Duration { .milliseconds(500) }

    @ViewBuilder let content: () -> Content
    @State private var isOpen = false

    var body: some View {
        if isOpen {
            content()
        } else {
            Color.black.ignoresSafeArea()
                .onAppear {
                    Task {
                        await SettingsHandoff.shared.pull()
                        #if LOCKED_CAPTURE
                            installLooks()  // before the camera screen reads its library
                        #endif
                        isOpen = true
                    }
                    Task {
                        try? await Task.sleep(for: Self.longestWait)
                        isOpen = true
                    }
                }
        }
    }

    #if LOCKED_CAPTURE
        private func installLooks() {
            guard let looks = LockScreenLooks.load(from: SharedDefaults.store), let store = LookStore.shared else {
                return
            }
            do { try looks.install(into: store) } catch {
                Log.settings.error("Couldn't unpack the handed over looks: \(error, privacy: .public)")
            }
        }
    #endif
}
