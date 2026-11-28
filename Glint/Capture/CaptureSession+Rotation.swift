import AVFoundation

extension CaptureSession {
    // MARK: Rotation

    /// Ties rotation to the active device and the on-screen preview, so it's rebuilt when either changes.
    /// The preview layer is found through the session's connections rather than handed in from the UI.
    func updateRotationCoordinator() {
        guard let device else { return }
        let previewLayer = session.connections.lazy.compactMap(\.videoPreviewLayer).first
        let coordinator = AVCaptureDevice.RotationCoordinator(device: device, previewLayer: previewLayer)
        rotationCoordinator = coordinator
        emit.yield(.session(.previewRotation(angle: coordinator.videoRotationAngleForHorizonLevelPreview)))
        // Gravity sets the subject angle as it changes (`orientation`); the coordinator's counts until the first
        // reading, and without motion hardware.
        let fallback: @Sendable (AVCaptureDevice.RotationCoordinator) -> Void = { [analyzer, orientation] c in
            let angle = CaptureRotation.angle(
                gravity: orientation.videoRotationAngle, coordinator: Double(c.videoRotationAngleForHorizonLevelCapture)
            )
            if let angle { analyzer.setSubjectAngle(Int(angle.rounded())) }
        }
        fallback(coordinator)
        rotationObservation = coordinator.observe(\.videoRotationAngleForHorizonLevelPreview, options: [.new]) {
            [emit] c, _ in
            fallback(c)
            emit.yield(.session(.previewRotation(angle: c.videoRotationAngleForHorizonLevelPreview)))
        }
    }

    /// Turns the saved file upright from gravity, read now. The rotation coordinator is only the fallback, for
    /// before the first reading: in the Lock Screen extension it never leaves portrait.
    func applyCaptureRotation(to output: AVCaptureOutput) {
        let fallback = rotationCoordinator.map { Double($0.videoRotationAngleForHorizonLevelCapture) }
        guard
            let angle = CaptureRotation.angle(gravity: orientation.videoRotationAngle, coordinator: fallback)
                .map({ CGFloat($0) }),
            let conn = output.connection(with: .video), conn.isVideoRotationAngleSupported(angle)
        else { return }
        conn.videoRotationAngle = angle
    }
}
