import Foundation
import Testing

@testable import Glint

/// What crosses between the app and the Lock Screen camera. The system's app context is stood in for by a box both
/// copies read and write.
@MainActor
@Suite("Settings handoff")
struct SettingsHandoffTests {
    actor Box {
        var data: Data?
        var writes = 0
        var isBroken = false
        func write(_ new: Data) throws {
            if isBroken { throw CocoaError(.fileWriteUnknown) }
            data = new
            writes += 1
        }
        func setBroken(_ broken: Bool) { isBroken = broken }
    }

    private func copy(_ box: Box, takesLooks: Bool = false) throws -> (SettingsHandoff, UserDefaults) {
        let name = "glint.tests.handoff-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defaults.removePersistentDomain(forName: name)
        let channel = SettingsHandoff.Channel(read: { await box.data }, write: { try await box.write($0) })
        return (SettingsHandoff(defaults: defaults, channel: channel, takesLooks: takesLooks), defaults)
    }

    @Test func theLockScreenCameraStartsWithTheAppsSettings() async throws {
        let box = Box()
        let (app, appDefaults) = try copy(box)
        let (lockScreen, lockDefaults) = try copy(box)
        let settings = SavedSettings(fileType: .raw, aspect: .oneOne)
        settings.save(to: appDefaults)
        appDefaults.set(RailSide.left.rawValue, forKey: RailSide.key)
        await app.push()
        await lockScreen.pull()
        #expect(SavedSettings.load(from: lockDefaults) == settings)
        #expect(lockDefaults.string(forKey: RailSide.key) == RailSide.left.rawValue)
    }

    @Test func looksGoToTheLockScreenCameraAndNeverBack() async throws {
        let box = Box()
        let (app, appDefaults) = try copy(box)
        let (lockScreen, lockDefaults) = try copy(box, takesLooks: true)
        SavedSettings(fileType: .heic).save(to: appDefaults)
        appDefaults.set(Data([1]), forKey: LockScreenLooks.key)
        await app.push()
        await lockScreen.pull()
        #expect(lockDefaults.data(forKey: LockScreenLooks.key) == Data([1]))
        appDefaults.set(Data([2]), forKey: LockScreenLooks.key)
        SavedSettings(fileType: .raw).save(to: lockDefaults)
        await lockScreen.push()
        await app.pull()
        #expect(appDefaults.data(forKey: LockScreenLooks.key) == Data([2]))
    }

    @Test func changesMadeThereComeBack() async throws {
        let box = Box()
        let (app, appDefaults) = try copy(box)
        let (lockScreen, lockDefaults) = try copy(box)
        SavedSettings(fileType: .raw).save(to: appDefaults)
        await app.push()
        await lockScreen.pull()
        SavedSettings(fileType: .heic).save(to: lockDefaults)
        await lockScreen.push()
        await app.pull()
        #expect(SavedSettings.load(from: appDefaults)?.fileType == .heic)
    }

    @Test func aChangeNotYetHandedOverIsntUndone() async throws {
        let box = Box()
        let (app, defaults) = try copy(box)
        SavedSettings(fileType: .raw).save(to: defaults)
        await app.push()
        await box.setBroken(true)
        SavedSettings(fileType: .heic).save(to: defaults)
        await app.push()
        await app.pull()
        #expect(SavedSettings.load(from: defaults)?.fileType == .heic)
        await box.setBroken(false)
        await app.push()
        #expect(await box.writes == 2)
    }

    @Test func theFirstPullHandsOverWhatsHere() async throws {
        let box = Box()
        let (app, defaults) = try copy(box)
        await app.pull()
        #expect(await box.data == nil)  // nothing saved yet
        SavedSettings(fileType: .raw).save(to: defaults)
        await app.pull()
        await app.push()
        #expect(await box.writes == 1)  // unchanged settings aren't sent twice
    }

    @Test func fullSettingsFitTheSystemsLimit() async throws {
        let box = Box()
        let (app, defaults) = try copy(box)
        let controller = CameraController(defaults: defaults)
        controller.savedSettings.save(to: defaults)
        defaults.set(RailSide.right.rawValue, forKey: RailSide.key)
        await app.push()
        let data = try #require(await box.data)
        #expect(try JSONEncoder().encode(data).count <= SettingsHandoff.byteLimit)

        // and with as much as the looks may take, in bytes that won't compress
        let share = LockScreenLooks.byteBudget / LookCatalog.maxOnLockScreen
        let entries = (0..<LookCatalog.maxOnLockScreen).map { _ in
            LockScreenLooks.Entry(
                id: UUID().uuidString, name: String(repeating: "W", count: LookCatalog.maxNameLength),
                inputSpace: .glintNeutral, table: Data((0..<share).map { _ in UInt8.random(in: 0...255) }))
        }
        LockScreenLooks(entries: entries).save(to: defaults)
        await app.push()
        let full = try #require(await box.data)
        #expect(full != data)
        #expect(try JSONEncoder().encode(full).count <= SettingsHandoff.byteLimit)
    }
}
