import Foundation

/// A choice in the lens picker, described by its zoom relative to the main (1×) camera: one of the back cameras, or
/// a crop of the main one.
struct Lens: Identifiable, Hashable, Sendable {
    let id: String
    let deviceID: String  // AVCaptureDevice.uniqueID
    let zoom: Double
    private(set) var crop = CentreCrop.whole
    /// The closest this camera focuses, in millimetres. Nil when the device doesn't say.
    let nearestMillimetres: Int?

    /// "0.5×", "1×", "3×"
    var label: String { zoom < 1 ? String(format: "%.1f×", zoom) : String(format: "%g×", zoom) }

    /// Zoom factors iPhones actually ship with. Estimates from field of view run slightly off, so they snap to these.
    static let shippingZooms: [Double] = [0.5, 1, 2, 2.5, 3, 5]

    /// Works out the zoom from horizontal fields of view in degrees (`AVCaptureDevice.Format.videoFieldOfView`).
    /// `minimumFocusDistance` is what `AVCaptureDevice.minimumFocusDistance` returns: millimetres, or -1 for unknown.
    init(id: String, fieldOfView: Float, mainFieldOfView: Float, minimumFocusDistance: Int = -1) {
        let halfTan = { (degrees: Float) in tan(Double(degrees) * .pi / 360) }
        let estimate = halfTan(mainFieldOfView) / halfTan(fieldOfView)
        self.id = id
        self.deviceID = id
        self.nearestMillimetres = minimumFocusDistance > 0 ? minimumFocusDistance : nil
        self.zoom = Self.shippingZooms.min { abs($0 - estimate) < abs($1 - estimate) } ?? estimate
    }

    private init(cropping main: Lens, to crop: CentreCrop) {
        id = Self.id(deviceID: main.deviceID, crop: crop)
        deviceID = main.deviceID
        zoom = crop.factor
        self.crop = crop
        nearestMillimetres = main.nearestMillimetres
    }

    static func id(deviceID: String, crop: CentreCrop) -> String {
        crop == .whole ? deviceID : "\(deviceID)@\(crop.factor)"
    }

    /// Adds the 2× crop of the main camera, on a phone with no 2× camera of its own.
    static func addingCrop(to lenses: [Lens], mainID: String) -> [Lens] {
        let crop = CentreCrop(factor: 2)
        guard !lenses.contains(where: { $0.zoom == crop.factor }), let main = lenses.first(where: { $0.id == mainID })
        else { return lenses }
        return (lenses + [Lens(cropping: main, to: crop)]).sorted { $0.zoom < $1.zoom }
    }

    /// The lens to go back to when the one in use is a crop that's no longer offered; nil when it can stay.
    static func replacement(for currentID: String, in lenses: [Lens], mode: CaptureMode, fileType: PhotoFileType)
        -> Lens?
    {
        let offered = offered(lenses, mode: mode, fileType: fileType)
        guard let current = lenses.first(where: { $0.id == currentID }), !offered.contains(current) else { return nil }
        return offered.first { $0.deviceID == current.deviceID }
    }

    /// A DNG always holds the whole sensor, so a crop is offered only where the saved file is a HEIC alone.
    static func offered(_ lenses: [Lens], mode: CaptureMode, fileType: PhotoFileType) -> [Lens] {
        mode == .photo && fileType == .heic ? lenses : lenses.filter { $0.crop == .whole }
    }
}
