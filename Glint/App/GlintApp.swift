import SwiftUI

@main
struct GlintApp: App {
    var body: some Scene {
        WindowGroup {
            // Unit tests run inside the app, and only one capture session can have the camera: the camera screen's
            // would interrupt a test's, and reset the exposure on the device they share.
            if !Self.isHostingUnitTests { SettingsGate { ContentView() } }
        }
    }

    private static var isHostingUnitTests: Bool {
        #if DEBUG
            ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
        #else
            false
        #endif
    }
}
