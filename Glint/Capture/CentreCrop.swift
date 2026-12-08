import CoreGraphics

/// The middle of the frame that a cropping lens keeps. The camera can't zoom for it: a Bayer RAW capture requires a
/// `videoZoomFactor` of 1 (AVCapturePhotoOutput.h). So the viewfinder enlarges the middle itself and the photo is
/// cropped when it's developed.
struct CentreCrop: Hashable, Sendable {
    let factor: Double

    static let whole = CentreCrop(factor: 1)

    /// The part of a frame of `size` that's kept.
    func rect(in size: CGSize) -> CGRect {
        let kept = CGSize(width: size.width / factor, height: size.height / factor)
        return CGRect(
            x: (size.width - kept.width) / 2, y: (size.height - kept.height) / 2, width: kept.width,
            height: kept.height)
    }

    /// Whether the middle of `rect`, in 0 … 1 of the frame (either way up), is in the picture.
    func keeps(_ rect: CGRect) -> Bool {
        self.rect(in: CGSize(width: 1, height: 1)).contains(CGPoint(x: rect.midX, y: rect.midY))
    }

    /// Where a point of the whole frame, drawn at `size`, lands once the middle is enlarged to fill it.
    func enlarged(_ point: CGPoint, in size: CGSize) -> CGPoint {
        CGPoint(
            x: (point.x - size.width / 2) * factor + size.width / 2,
            y: (point.y - size.height / 2) * factor + size.height / 2)
    }

    func enlarged(_ rect: CGRect, in size: CGSize) -> CGRect {
        CGRect(
            origin: enlarged(rect.origin, in: size),
            size: CGSize(width: rect.width * factor, height: rect.height * factor))
    }
}
