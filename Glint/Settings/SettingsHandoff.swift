import AppIntents
import Foundation
import os

/// Passes settings between the app and the Lock Screen camera. The system keeps the Lock Screen camera out of the
/// app's files and defaults, so the one way across is the camera intent's app context, which either side may read
/// and write. Each copy remembers what it last exchanged: a context that differs from that is the other copy's
/// news, and local settings that differ from it are this copy's.
@MainActor
final class SettingsHandoff {
    /// Where the context is kept: the system's, or a test's.
    struct Channel: Sendable {
        var read: @Sendable () async throws -> Data?
        var write: @Sendable (Data) async throws -> Void
    }

    private struct Snapshot: Equatable {
        var settings: SavedSettings
        var railSide: String?
        var looks: Data?  // `LockScreenLooks`
    }

    #if LOCKED_CAPTURE
        static let shared = SettingsHandoff(defaults: SharedDefaults.store, channel: .system, takesLooks: true)
    #else
        static let shared = SettingsHandoff(defaults: SharedDefaults.store, channel: .system)
    #endif
    static let exchangedKey = "handedOffSettings"
    /// The system's limit on an app context.
    static let byteLimit = 4096

    private let defaults: UserDefaults
    private let channel: Channel?
    /// Looks go one way: the Lock Screen camera takes the app's, and the app never takes them back.
    private let takesLooks: Bool
    private var last: Task<Void, Never>?

    init(defaults: UserDefaults, channel: Channel?, takesLooks: Bool = false) {
        self.defaults = defaults
        self.channel = channel
        self.takesLooks = takesLooks
    }

    /// Takes up what the other copy handed over since the last exchange. With nothing handed over yet, hands over
    /// what's here.
    func pull() async {
        await inTurn { channel in
            guard let data = try await channel.read(), let theirs = Self.decode(data) else {
                return try await self.send(to: channel)
            }
            guard theirs != self.exchanged else { return }
            theirs.settings.save(to: self.defaults)
            if let railSide = theirs.railSide { self.defaults.set(railSide, forKey: RailSide.key) }
            if self.takesLooks { self.defaults.set(theirs.looks, forKey: LockScreenLooks.key) }
            self.defaults.set(data, forKey: Self.exchangedKey)
            Log.settings.notice("[\(Log.copy, privacy: .public)] took up handed over settings")
        }
    }

    /// Hands over what's here, if it has changed since the last exchange.
    func push() async {
        await inTurn { try await self.send(to: $0) }
    }

    private var exchanged: Snapshot? {
        defaults.data(forKey: Self.exchangedKey).flatMap(Self.decode)
    }

    /// The snapshot as it crosses. The settings are compressed JSON, which is about half the size, to leave the looks
    /// as much of the system's limit as can be; they're already compressed.
    private struct Wire: Codable {
        var settings: Data
        var railSide: String?
        var looks: Data?
    }

    private static func encode(_ snapshot: Snapshot) throws -> Data {
        let settings = try (JSONEncoder().encode(snapshot.settings) as NSData).compressed(using: .zlib) as Data
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        return try encoder.encode(Wire(settings: settings, railSide: snapshot.railSide, looks: snapshot.looks))
    }

    private static func decode(_ data: Data) -> Snapshot? {
        guard let wire = try? PropertyListDecoder().decode(Wire.self, from: data),
            let json = try? (wire.settings as NSData).decompressed(using: .zlib) as Data,
            let settings = try? JSONDecoder().decode(SavedSettings.self, from: json)
        else { return nil }
        return Snapshot(settings: settings, railSide: wire.railSide, looks: wire.looks)
    }

    private func send(to channel: Channel) async throws {
        guard let settings = SavedSettings.load(from: defaults) else { return }
        let mine = Snapshot(
            settings: settings, railSide: defaults.string(forKey: RailSide.key),
            looks: defaults.data(forKey: LockScreenLooks.key))
        guard mine != exchanged else { return }
        let data = try Self.encode(mine)
        try await channel.write(data)
        defaults.set(data, forKey: Self.exchangedKey)
        Log.settings.notice("[\(Log.copy, privacy: .public)] handed over settings, \(data.count) bytes")
    }

    /// One exchange at a time, so a read can't overtake a write still on its way.
    private func inTurn(_ exchange: @escaping @MainActor (Channel) async throws -> Void) async {
        guard let channel else { return }
        let previous = last
        let next = Task {
            await previous?.value
            do {
                try await exchange(channel)
            } catch {
                Log.settings.error(
                    "[\(Log.copy, privacy: .public)] settings handoff failed: \(error, privacy: .public)")
            }
        }
        last = next
        await next.value
    }
}

extension SettingsHandoff.Channel {
    /// The camera intent's app context. Nil before iOS 18, which has no Lock Screen camera.
    static var system: Self? {
        guard #available(iOS 18.0, *) else { return nil }
        return Self(
            read: { try await GlintCaptureIntent.appContext },
            write: { try await GlintCaptureIntent.updateAppContext($0) })
    }
}
