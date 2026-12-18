import CoreGraphics
import CoreLocation
import Foundation

/// What happens to a photo once it's captured: develop it if a HEIC is wanted, save the files, and draw the review
/// image. Slow, so it runs off the main actor; `ShotLibrary` keeps the result among this session's shots.
struct PhotoProcessor: Sendable {
    struct Result: Sendable {
        let review: ReviewImage?  // nil if the review image couldn't be drawn; the photo is saved regardless
        let info: PhotoInfo  // as saved: a developed HEIC has its own size and file size
        let developTime: Double  // seconds; 0 when nothing was developed
        let renderTime: Double
    }

    private let developer: PhotoDeveloper

    init(developer: PhotoDeveloper = PhotoDeveloper(renderer: ReviewImageRenderer())) {
        self.developer = developer
    }

    /// Prepares RAW decoding before the first shot; see `PhotoDeveloper.warmUp`.
    func warmUp() async {
        await developer.warmUp()
    }

    /// `location` tags the Photos copy. `report` receives short user-facing results and may be called on any queue.
    func process(_ photo: CapturedPhoto, location: CLLocation?, report: @escaping @Sendable (String) -> Void) async
        -> Result
    {
        // HEIC: the DNG is developed (and cropped) into a HEIC, which replaces it everywhere.
        // RAW+HEIC: the same, but the DNG is saved alongside it. Review shows the HEIC, which has the crop.
        var heic: Data?
        var info = photo.info
        var developTime = 0.0
        if photo.needsDevelopment {
            let t0 = CFAbsoluteTimeGetCurrent()
            heic = await developer.develop(photo.data, aspect: photo.aspect, crop: photo.crop, look: photo.look)
            if let heic {
                let size = Self.savedSize(
                    width: info.pixelWidth, height: info.pixelHeight, aspect: photo.aspect, crop: photo.crop)
                info = info.saved(
                    pixelWidth: size?.width, pixelHeight: size?.height, crop: photo.crop,
                    fileBytes: photo.keepsDNG ? info.fileBytes + heic.count : heic.count, look: photo.look)
            } else {
                report(photo.keepsDNG ? "Develop failed, saving DNG only" : "Develop failed, saving DNG")
            }
            developTime = CFAbsoluteTimeGetCurrent() - t0
        } else if !photo.keepsDNG, !photo.aspect.isFullSensor || photo.crop != .whole {
            // The camera's own HEIC, from a lens that offers no Bayer RAW: cropped the same way a developed one is.
            if let cropped = await developer.crop(photo.data, aspect: photo.aspect, crop: photo.crop) {
                heic = cropped
                let size = Self.savedSize(
                    width: info.pixelWidth, height: info.pixelHeight, aspect: photo.aspect, crop: photo.crop)
                info = info.saved(
                    pixelWidth: size?.width, pixelHeight: size?.height, crop: photo.crop, fileBytes: cropped.count)
            } else {
                report("Couldn't crop the photo, saving the full frame")
            }
        }
        // Saving doesn't hold up the review image.
        let dng = photo.data, developed = heic
        Task.detached(priority: .utility) {
            if let developed, photo.keepsDNG {
                MediaLibrary.savePhotoPair(
                    heic: developed, dng: dng, captureID: photo.captureID, location: location, report: report)
            } else if let developed {
                MediaLibrary.savePhoto(
                    developed, isRAW: false, captureID: photo.captureID, location: location, report: report)
            } else {
                let isRAW = photo.keepsDNG || photo.needsDevelopment  // a failed develop still saves the DNG
                MediaLibrary.savePhoto(
                    dng, isRAW: isRAW, captureID: photo.captureID, location: location, report: report)
            }
        }
        let t0 = CFAbsoluteTimeGetCurrent()
        // Queued with the develops, so a burst's RAW decodes don't run side by side.
        let review =
            if let heic { await developer.review(heic, isRAW: false) } else {
                await developer.review(photo.data, isRAW: photo.keepsDNG || photo.needsDevelopment)
            }
        return Result(review: review, info: info, developTime: developTime, renderTime: CFAbsoluteTimeGetCurrent() - t0)
    }

    /// The pixel size after the lens's crop and then `aspect`'s, from the capture's size.
    static func savedSize(width: Int?, height: Int?, aspect: AspectRatio, crop: CentreCrop = .whole) -> (
        width: Int, height: Int
    )? {
        guard let width, let height else { return nil }
        let lens = crop.rect(in: CGSize(width: width, height: height))
        let kept = aspect.cropRect(in: lens.size).integral
        return (Int(kept.width), Int(kept.height))
    }
}
