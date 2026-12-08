import Testing

@testable import Glint

struct LensTests {
    /// Main (1×) camera's horizontal field of view on recent iPhones, in degrees.
    private let mainFOV: Float = 69.4

    @Test(arguments: [
        (Float(108.0), 0.5, "0.5×"),  // ultra wide
        (69.4, 1, "1×"),
        (36.6, 2, "2×"),
        (28.4, 2.5, "2.5×"),
        (24.3, 3, "3×"),
        (14.8, 5, "5×"),
    ])
    func zoomSnapsToShippingFactors(fieldOfView: Float, zoom: Double, label: String) {
        let lens = Lens(id: "lens", fieldOfView: fieldOfView, mainFieldOfView: mainFOV)
        #expect(lens.zoom == zoom)
        #expect(lens.label == label)
    }

    @Test func zoomIsAlwaysAShippingFactor() {
        for fov in stride(from: Float(10), through: 120, by: 0.5) {
            let lens = Lens(id: "lens", fieldOfView: fov, mainFieldOfView: mainFOV)
            #expect(Lens.shippingZooms.contains(lens.zoom), "fov \(fov)")
        }
    }

    private func lens(_ id: String, _ fieldOfView: Float) -> Lens {
        Lens(id: id, fieldOfView: fieldOfView, mainFieldOfView: mainFOV)
    }

    @Test func aPhoneWithoutATwoTimesCameraOffersACropOfTheMainOne() throws {
        let lenses = Lens.addingCrop(to: [lens("main", 69.4), lens("tele", 24.3)], mainID: "main")
        #expect(lenses.map(\.label) == ["1×", "2×", "3×"])
        let crop = try #require(lenses.first { $0.zoom == 2 })
        #expect(crop.deviceID == "main")
        #expect(crop.crop == CentreCrop(factor: 2))
        #expect(crop.id != "main")
        #expect(crop.id == Lens.id(deviceID: "main", crop: crop.crop))
    }

    @Test func noCropBesideATwoTimesCamera() {
        let both = [lens("main", 69.4), lens("tele", 36.6)]
        #expect(Lens.addingCrop(to: both, mainID: "main") == both)
    }

    @Test(arguments: [CaptureMode.photo, .video], PhotoFileType.allCases)
    func theCropIsOfferedOnlyForHEICPhotos(mode: CaptureMode, fileType: PhotoFileType) {
        let lenses = Lens.addingCrop(to: [lens("main", 69.4)], mainID: "main")
        let offered = Lens.offered(lenses, mode: mode, fileType: fileType).map(\.label)
        #expect(offered == (mode == .photo && fileType == .heic ? ["1×", "2×"] : ["1×"]))
    }

    @Test(arguments: [(120, 120), (-1, nil), (0, nil)])
    func nearestDistanceIsKnownOnlyWhenTheDeviceReportsOne(reported: Int, nearest: Int?) {
        let lens = Lens(id: "lens", fieldOfView: 69.4, mainFieldOfView: mainFOV, minimumFocusDistance: reported)
        #expect(lens.nearestMillimetres == nearest)
    }

    @Test func leavingHEICPhotosGoesBackFromTheCropToItsCamera() throws {
        let lenses = Lens.addingCrop(to: [lens("main", 69.4), lens("tele", 24.3)], mainID: "main")
        let crop = try #require(lenses.first { $0.crop != .whole })
        for (mode, fileType) in [(CaptureMode.photo, PhotoFileType.raw), (.photo, .rawAndHEIC), (.video, .heic)] {
            #expect(Lens.replacement(for: crop.id, in: lenses, mode: mode, fileType: fileType)?.id == "main")
        }
        #expect(Lens.replacement(for: crop.id, in: lenses, mode: .photo, fileType: .heic) == nil)
        #expect(Lens.replacement(for: "tele", in: lenses, mode: .photo, fileType: .raw) == nil)
    }
}
