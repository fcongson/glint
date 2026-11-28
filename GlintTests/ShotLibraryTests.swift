import CoreLocation
import Testing
import UIKit

@testable import Glint

/// This session's shots: the thumbnail on the review button, how many are kept, and the place name that arrives
/// after a shot does.
@MainActor
@Suite("Shot library")
struct ShotLibraryTests {
    private func review() throws -> ReviewImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let image = UIGraphicsImageRenderer(size: CGSize(width: 40, height: 30), format: format).image { context in
            UIColor.orange.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 40, height: 30))
        }
        return try #require(ReviewImage(image))
    }

    private let info = PhotoInfo(metadata: [:], format: .heic, whiteBalance: .auto, fileBytes: 0)

    private func eventually(_ condition: () -> Bool) async -> Bool {
        for _ in 0..<100 {
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(20))
        }
        return condition()
    }

    @Test func thePreviewShowsUntilTheReviewImageArrives() throws {
        let library = ShotLibrary(placeName: { _ in nil })
        let preview = UIImage()
        library.showPreview(preview)
        #expect(library.lastThumbnail === preview)
        #expect(library.shots.isEmpty)

        let image = try review()
        library.add(image, info: info, location: nil)
        #expect(library.lastThumbnail === image.thumbnail)
        #expect(library.shots.count == 1)
    }

    @Test func keepsOnlyTheNewestShots() throws {
        let library = ShotLibrary(maxShots: 2, placeName: { _ in nil })
        let image = try review()
        for _ in 0..<3 { library.add(image, info: info, location: nil) }
        #expect(library.shots.count == 2)
        #expect(library.reviewEntries().map(\.id) == library.shots.map(\.id.uuidString))
        #expect(library.reviewEntries().allSatisfy { !$0.canDelete })
    }

    @Test func aPlaceNameIsAttachedWhenItArrives() async throws {
        let library = ShotLibrary(placeName: { _ in "Wellington" })
        library.add(try review(), info: info, location: CLLocation(latitude: -41.29, longitude: 174.78))
        #expect(await eventually { library.shots.first?.place == "Wellington" })
    }

    @Test func noLocationMeansNoLookup() throws {
        let library = ShotLibrary(placeName: { _ in
            Issue.record("looked up a place for a shot without a location")
            return nil
        })
        library.add(try review(), info: info, location: nil)
        #expect(library.shots.first?.place == nil)
    }

    private func thumbnail() -> UIImage {
        UIGraphicsImageRenderer(size: CGSize(width: 4, height: 4)).image { _ in }
    }

    @Test func comingBackToTheAppShowsAPhotoSavedMeanwhile() async {
        let library = ShotLibrary(placeName: { _ in nil })
        let old = thumbnail(), fromLockScreen = thumbnail()
        library.showPreview(old)
        library.developed(nil, info: info, location: nil)
        await library.showLatestSaved(canRead: true, latest: { fromLockScreen })
        #expect(library.lastThumbnail === fromLockScreen)
        #expect(library.shots.isEmpty)  // review still shows only this session's shots
    }

    @Test func aShotStillBeingDevelopedKeepsItsPreview() async {
        let library = ShotLibrary(placeName: { _ in nil })
        let preview = thumbnail()
        library.showPreview(preview)
        await library.showLatestSaved(canRead: true, latest: { UIImage() })
        #expect(library.lastThumbnail === preview)
    }

    @Test func aShotThatArrivesWhileTheLibraryIsReadKeepsItsPreview() async {
        let library = ShotLibrary(placeName: { _ in nil })
        let preview = thumbnail()
        await library.showLatestSaved(
            canRead: true,
            latest: {
                library.showPreview(preview)
                return UIImage()
            })
        #expect(library.lastThumbnail === preview)
    }

    @Test func theLibraryCanShowAgainOnceTheShotIsDevelopedOrFailed() async throws {
        let library = ShotLibrary(placeName: { _ in nil })
        let latest = thumbnail()
        library.showPreview(thumbnail())
        library.add(try review(), info: info, location: nil)
        await library.showLatestSaved(canRead: true, latest: { latest })
        #expect(library.lastThumbnail === latest)

        library.showPreview(thumbnail())
        library.developed(nil, info: info, location: nil)
        let next = thumbnail()
        await library.showLatestSaved(canRead: true, latest: { next })
        #expect(library.lastThumbnail === next)
    }

    @Test func nothingChangesWithoutReadAccess() async {
        let library = ShotLibrary(placeName: { _ in nil })
        let shown = thumbnail()
        library.showPreview(shown)
        library.developed(nil, info: info, location: nil)
        await library.showLatestSaved(canRead: false, latest: { UIImage() })
        #expect(library.lastThumbnail === shown)
    }

    @Test func theLibraryWaitsUntilEveryPreviewShownHasBeenDeveloped() async throws {
        let library = ShotLibrary(placeName: { _ in nil })
        let second = thumbnail()
        library.showPreview(thumbnail())
        library.showPreview(second)
        library.add(try review(), info: info, location: nil)  // the first is developed, the second isn't
        let developed = library.lastThumbnail
        await library.showLatestSaved(canRead: true, latest: { UIImage() })
        #expect(library.lastThumbnail === developed)

        library.developed(nil, info: info, location: nil)  // the second failed
        let latest = thumbnail()
        await library.showLatestSaved(canRead: true, latest: { latest })
        #expect(library.lastThumbnail === latest)
    }

    @Test func aResultWithNoPreviewBeforeItDoesNotMakeTheLibraryForgetTheNextOne() async throws {
        let library = ShotLibrary(placeName: { _ in nil })
        library.developed(nil, info: info, location: nil)
        library.add(try review(), info: info, location: nil)
        let preview = thumbnail()
        library.showPreview(preview)
        await library.showLatestSaved(canRead: true, latest: { UIImage() })
        #expect(library.lastThumbnail === preview)
    }
}
