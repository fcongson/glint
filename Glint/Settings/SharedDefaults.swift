import Foundation
import os

/// Where Glint keeps its settings. In the app that's the app group's defaults. The system keeps the Lock Screen
/// capture extension out of the group, so it uses its own, which `SettingsHandoff` fills from the app's.
enum SharedDefaults {
    static let groupID = "group.com.frankcongson.glint"

    /// The keys the app kept in its own defaults before the group existed.
    static let migratedKeys = [SavedSettings.key, WhiteLevelStore.key, RailSide.key, DebugInfo.key]

    nonisolated(unsafe) static let store: UserDefaults = {
        #if LOCKED_CAPTURE
            return .standard
        #else
            guard let shared = UserDefaults(suiteName: groupID) else { return .standard }
            migrate(from: .standard, to: shared)
            return shared
        #endif
    }()

    /// Copies what `old` has for each migrated key into `shared`, unless `shared` already has its own: once the
    /// group holds a setting, that's the one both copies of Glint use, and the old value mustn't bring it back.
    static func migrate(from old: UserDefaults, to shared: UserDefaults) {
        for key in migratedKeys where shared.object(forKey: key) == nil {
            if let value = old.object(forKey: key) {
                shared.set(value, forKey: key)
                Log.settings.notice(
                    "[\(Log.copy, privacy: .public)] moved \(key, privacy: .public) into the shared settings")
            }
        }
    }
}
