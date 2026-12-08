import AVFoundation

extension CaptureSession {
    // MARK: Lens switching

    /// Emits `.lensChanged` once the new lens is live. A new device starts in auto. Between the main camera and its
    /// crop the device stays as it is, and only what's kept of its frames changes.
    func switchLens(to lens: Lens) {
        guard let newDev = lensDevices[lens.deviceID] else { return }
        if newDev != device {
            replaceInput(with: newDev)
        } else if focusHeld || exposureHeld {
            // The same device would keep a long press's lock, which a lens change ends.
            let manualFocus = manualFocusPosition != nil
            withLockedDevice(newDev, failure: "Focus") { DeviceControl.resumeContinuous($0, manualFocus: manualFocus) }
        }
        guard let current = device else { return }
        lensCrop = current == newDev ? lens.crop : .whole
        analyzer.setCrop(lensCrop)

        if isVideo { configureVideoFormat(current) }  // each lens has its own formats
        let info = applyDeviceSettings(current)
        updateRotationCoordinator()
        emit.yield(.device(.videoCapabilities(videoCapabilities(current))))
        emit.yield(.device(.lensChanged(info)))
    }

    private func replaceInput(with newDev: AVCaptureDevice) {
        guard let newInput = try? AVCaptureDeviceInput(device: newDev) else { return }
        session.beginConfiguration()
        if let old = videoInput { session.removeInput(old) }
        if session.canAddInput(newInput) {
            session.addInput(newInput)
            videoInput = newInput
            device = newDev
        } else if let old = videoInput {
            session.addInput(old)  // roll back
        }
        updateResponsiveCapture()
        setConnections()  // the new input's connections, set before the commit so they don't wait after it
        session.commitConfiguration()
        restoreAfterReconfiguration()
    }
}
