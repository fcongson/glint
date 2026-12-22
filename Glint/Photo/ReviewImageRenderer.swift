import CoreImage
import ImageIO
import UIKit

/// Turns captured photo data into the small image shown in review.
/// Slow enough that it shouldn't run on main.
///
/// `@unchecked Sendable`: the only stored state is a `CIContext`, which Apple documents as thread-safe
/// but which isn't annotated as Sendable.
struct ReviewImageRenderer: @unchecked Sendable {
    /// Longest side of the review image, in pixels.
    static let maxPixelSize: CGFloat = 1400

    /// Each render here is a one-off (a different photo every time), so there's nothing for Core Image to gain
    /// from keeping intermediate buffers around between them.
    private let ciContext = CIContext(options: [.cacheIntermediates: false])

    /// Develops a Bayer DNG at full resolution into HEIC data, with the optional enhancements switched off so the
    /// result looks like the RAW itself, then given `look`, cut to the lens's `crop` and then to `aspect`. Slow; run
    /// off the main actor.
    func developHEIC(from dng: Data, aspect: AspectRatio, crop: CentreCrop = .whole, look: Look = .neutral) -> Data? {
        guard let filter = CIRAWFilter(imageData: dng, identifierHint: RAWImage.typeIdentifier) else { return nil }
        filter.luminanceNoiseReductionAmount = 0
        filter.colorNoiseReductionAmount = 0
        filter.sharpnessAmount = 0
        filter.contrastAmount = 0
        filter.detailAmount = 0
        filter.moireReductionAmount = 0
        filter.boostAmount = 0
        filter.boostShadowAmount = 0
        guard var image = filter.outputImage else { return nil }
        image = Self.applying(look, to: image)
        return encodeHEIC(image, aspect: aspect, crop: crop, metadataFrom: dng, look: look)
    }

    /// `image` with `look`'s table applied, in the colour space the look asks for; unchanged for Neutral and for a look
    /// whose table can't be read.
    static func applying(_ look: Look, to image: CIImage, tables: LookTables = .shared) -> CIImage {
        tables.prepared(for: look).map { image.applying($0.table, in: $0.space) } ?? image
    }

    /// The camera's own HEIC (what's saved when Bayer RAW isn't offered, on some lenses) cropped to `aspect`, which
    /// would otherwise ignore the ASPECT setting. Nil when it can't be decoded; the caller keeps the original.
    func cropHEIC(_ heic: Data, aspect: AspectRatio, crop: CentreCrop = .whole) -> Data? {
        guard !aspect.isFullSensor || crop != .whole,
            let image = CIImage(data: heic, options: [.applyOrientationProperty: true])
        else { return nil }
        return encodeHEIC(image, aspect: aspect, crop: crop, metadataFrom: heic, look: nil)
    }

    /// Crops an upright image and writes it as HEIC carrying `metadataFrom`'s metadata.
    private func encodeHEIC(
        _ developed: CIImage, aspect: AspectRatio, crop: CentreCrop, metadataFrom dng: Data, look: Look?
    ) -> Data? {
        var image = developed
        guard let colorSpace = CGColorSpace(name: CGColorSpace.displayP3) else { return nil }
        if !aspect.isFullSensor || crop != .whole {
            // The image is already upright, so the crop's long side is the image's long side.
            let extent = image.extent
            let lens = crop.rect(in: extent.size)
            let framed = aspect.isFullSensor ? CGRect(origin: .zero, size: lens.size) : aspect.cropRect(in: lens.size)
            let kept = framed.offsetBy(dx: extent.minX + lens.minX, dy: extent.minY + lens.minY).integral
            image = image.cropped(to: kept).transformed(by: CGAffineTransform(translationX: -kept.minX, y: -kept.minY))
        }
        guard let cgImage = ciContext.createCGImage(image, from: image.extent, format: .RGBA8, colorSpace: colorSpace)
        else { return nil }
        // Written with ImageIO rather than CIContext's HEIF export so the HEIC carries the DNG's metadata (capture
        // time, exposure, lens). Photos needs that to pair the two files in RAW+HEIC, and the HEIC needs it anyway.
        let output = NSMutableData()
        guard
            let destination = CGImageDestinationCreateWithData(
                output as CFMutableData, "public.heic" as CFString, 1, nil)
        else { return nil }
        CGImageDestinationAddImage(
            destination, cgImage,
            Self.developedProperties(from: dng, width: cgImage.width, height: cgImage.height, crop: crop, look: look)
                as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return output as Data
    }

    /// The DNG's metadata, adjusted for a developed image: the pixels are already upright (orientation 1) and may be
    /// cropped (new dimensions), and the DNG-only fields don't apply. A look, Neutral included, is named in the EXIF user comment.
    static func developedProperties(
        from dng: Data, width: Int, height: Int, crop: CentreCrop = .whole, look: Look? = nil
    ) -> [CFString: Any] {
        var properties: [CFString: Any] = [:]
        if let source = CGImageSourceCreateWithData(dng as CFData, nil),
            let copied = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        {
            properties = copied
        }
        properties[kCGImagePropertyDNGDictionary] = nil
        properties[kCGImagePropertyOrientation] = 1
        properties[kCGImagePropertyPixelWidth] = width
        properties[kCGImagePropertyPixelHeight] = height
        if var tiff = properties[kCGImagePropertyTIFFDictionary] as? [CFString: Any] {
            tiff[kCGImagePropertyTIFFOrientation] = 1
            properties[kCGImagePropertyTIFFDictionary] = tiff
        }
        if var exif = properties[kCGImagePropertyExifDictionary] as? [CFString: Any] {
            exif[kCGImagePropertyExifPixelXDimension] = width
            exif[kCGImagePropertyExifPixelYDimension] = height
            if crop != .whole {
                exif[kCGImagePropertyExifDigitalZoomRatio] = crop.factor
                if let focal = exif[kCGImagePropertyExifFocalLenIn35mmFilm] as? NSNumber {
                    exif[kCGImagePropertyExifFocalLenIn35mmFilm] = Int((focal.doubleValue * crop.factor).rounded())
                }
            }
            properties[kCGImagePropertyExifDictionary] = exif
        }
        if let look {
            var exif = properties[kCGImagePropertyExifDictionary] as? [CFString: Any] ?? [:]
            exif[kCGImagePropertyExifUserComment] = look.comment
            properties[kCGImagePropertyExifDictionary] = exif
        }
        return properties
    }

    func render(_ data: Data, isRAW: Bool) -> UIImage? {
        isRAW ? renderRAW(data) : renderProcessed(data)
    }

    /// HEIC/JPEG: ImageIO decodes straight to review size (and applies orientation)
    /// without materialising the full 12MP bitmap.
    private func renderProcessed(_ data: Data) -> UIImage? {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: Self.maxPixelSize,
        ]
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
            let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
        else { return nil }
        return UIImage(cgImage: cg)
    }

    /// DNG: decode at review size instead of the full sensor resolution.
    private func renderRAW(_ data: Data) -> UIImage? {
        guard let filter = CIRAWFilter(imageData: data, identifierHint: RAWImage.typeIdentifier) else { return nil }
        let longest = max(filter.nativeSize.width, filter.nativeSize.height)
        if longest > 0 { filter.scaleFactor = Float(min(1, Self.maxPixelSize / longest)) }
        filter.isDraftModeEnabled = true  // review image only: favour speed over final-quality decode
        guard let image = filter.outputImage,
            let cg = ciContext.createCGImage(image, from: image.extent)
        else { return nil }
        return UIImage(cgImage: cg)
    }
}

/// A review image as it's kept for the session: compressed, plus a small bitmap for the thumbnail button. Thirty
/// decoded review images would hold about 175 MB; compressed they're a few hundred kilobytes each, and review
/// decodes only the one on screen.
struct ReviewImage: Sendable {
    /// The thumbnail's short side, in pixels: the 48-point button at 3×, with room to spare.
    static let thumbnailPixels: CGFloat = 160

    let thumbnail: UIImage
    let data: Data  // JPEG

    init?(_ image: UIImage) {
        guard let data = image.jpegData(compressionQuality: 0.9) else { return nil }
        self.data = data
        let pixels = CGSize(width: image.size.width * image.scale, height: image.size.height * image.scale)
        let short = min(pixels.width, pixels.height)
        let shrink = short > 0 ? min(1, Self.thumbnailPixels / short) : 1
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let size = CGSize(width: (pixels.width * shrink).rounded(), height: (pixels.height * shrink).rounded())
        thumbnail = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
    }
}
