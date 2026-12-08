/// Which lenses the picker offers. Needs nothing private: switching goes through `switchLens`.
extension CameraController {
    var offeredLenses: [Lens] { Lens.offered(lenses, mode: captureMode, fileType: fileType) }

    /// What the picture is cut to by the lens in use.
    var currentCrop: CentreCrop { lenses.first { $0.id == currentLensID }?.crop ?? .whole }

    /// Goes back to the whole sensor when FILE or the mode stops offering the crop in use.
    func leaveUnofferedLens() {
        if let lens = Lens.replacement(for: currentLensID, in: lenses, mode: captureMode, fileType: fileType) {
            switchLens(to: lens)
        }
    }
}
