import AVFoundation
import CoreImage
import Foundation
import Testing
import os

@testable import Glint

/// Takes preview frames in place of the app's analyser: keeps the next one asked for, and each one's mean luma.
private final class FrameGrabber: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, @unchecked Sendable {
    struct Frame: Sendable {
        let width: Int, height: Int
        let planes: Data  // luma rows then interleaved chroma rows, without padding
        let attachments: [String: String]
    }

    let queue = DispatchQueue(label: "glint.measure")
    private let state = OSAllocatedUnfairLock(
        initialState: (wanted: false, frame: Frame?.none, means: [[Double]]()))

    func next() async throws -> Frame {
        state.withLock {
            $0.frame = nil; $0.wanted = true
        }
        for _ in 0..<400 {
            if let frame = state.withLock({ $0.frame }) { return frame }
            try await Task.sleep(for: .milliseconds(20))
        }
        throw CancellationError()
    }

    /// The average brightness `DevelopMatch` gives the next frame, in linear light.
    func nextPrediction(meter: DevelopMatch.Meter) async throws -> (Float, DevelopMatch.Meter) {
        gainMeter.withLock { $0 = meter }
        let frame = try await next()
        let gain = try #require(lastGain.withLock { $0 })
        let luma = frame.planes.prefix(frame.width * frame.height)
        let sum = luma.reduce(Float(0)) { $0 + min(DevelopMatch.curve[Int($1)] * gain, 1) }
        return (sum / Float(luma.count), meter)
    }

    private let gainMeter = OSAllocatedUnfairLock(initialState: DevelopMatch.Meter())
    private let lastGain = OSAllocatedUnfairLock<Float?>(initialState: nil)

    func takeMeans() -> [[Double]] {
        state.withLock { state in
            defer { state.means = [] }
            return state.means
        }
    }

    func captureOutput(
        _ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection
    ) {
        guard let buffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        let mean = Self.meanLuma(buffer)
        if state.withLock({ $0.wanted }) {
            let gain = DevelopMatch.gain(for: buffer, meter: gainMeter.withLock { $0 })
            lastGain.withLock { $0 = gain }
        }
        let frame = state.withLock { $0.wanted } ? Self.copy(buffer) : nil
        state.withLock { state in
            state.means.append([CFAbsoluteTimeGetCurrent(), mean])
            if let frame { state.frame = frame; state.wanted = false }
        }
    }

    private static func meanLuma(_ buffer: CVPixelBuffer) -> Double {
        guard let base = CVPixelBufferGetBaseAddressOfPlane(buffer, 0) else { return 0 }
        let row = CVPixelBufferGetBytesPerRowOfPlane(buffer, 0)
        var sum = 0, count = 0
        for y in stride(from: 0, to: CVPixelBufferGetHeightOfPlane(buffer, 0), by: 16) {
            for x in stride(from: 0, to: CVPixelBufferGetWidthOfPlane(buffer, 0), by: 16) {
                sum += Int(base.load(fromByteOffset: y * row + x, as: UInt8.self))
                count += 1
            }
        }
        return Double(sum) / Double(max(count, 1))
    }

    private static func copy(_ buffer: CVPixelBuffer) -> Frame {
        var planes = Data()
        for plane in 0..<CVPixelBufferGetPlaneCount(buffer) {
            guard let base = CVPixelBufferGetBaseAddressOfPlane(buffer, plane) else { continue }
            let bytes = CVPixelBufferGetWidthOfPlane(buffer, plane) * (plane == 0 ? 1 : 2)
            for y in 0..<CVPixelBufferGetHeightOfPlane(buffer, plane) {
                planes.append(
                    Data(bytes: base + y * CVPixelBufferGetBytesPerRowOfPlane(buffer, plane), count: bytes))
            }
        }
        var found: [String: String] = [:]
        for key in [kCVImageBufferYCbCrMatrixKey, kCVImageBufferColorPrimariesKey, kCVImageBufferTransferFunctionKey] {
            found[key as String] = CVBufferCopyAttachment(buffer, key, nil).map { "\($0)" } ?? "none"
        }
        return Frame(
            width: CVPixelBufferGetWidth(buffer), height: CVPixelBufferGetHeight(buffer), planes: planes,
            attachments: found)
    }
}

private struct DeviceReading: Sendable, Codable {
    let iso: Float
    let seconds: Double
    let offset: Float
    let gains: [Float]
}

private extension CaptureSession {
    func deliverFrames(to grabber: FrameGrabber) {
        analyzer.output.setSampleBufferDelegate(grabber, queue: grabber.queue)
        // Asked for as the histogram does, or a change of exposure mode switches the frames off again.
        setAnalysis(
            histogram: true, rgb: false, viewfinder: nil, subjects: SubjectNeed(detecting: false, faceOutput: false))
    }

    func reading() throws -> DeviceReading {
        let d = try #require(device)
        let g = d.deviceWhiteBalanceGains
        return DeviceReading(
            iso: d.iso, seconds: d.exposureDuration.seconds, offset: d.exposureTargetOffset,
            gains: [g.redGain, g.greenGain, g.blueGain])
    }

    func compensation() throws -> Float { try #require(device).exposureTargetBias }

    func rawMeter() throws -> String {
        let d = try #require(device)
        return "offset \(d.exposureTargetOffset) bias \(d.exposureTargetBias)"
    }

    func meter() throws -> DevelopMatch.Meter {
        let d = try #require(device)
        return DevelopMatch.Meter(
            targetOffset: d.exposureTargetOffset, bias: d.exposureTargetBias, point: d.exposurePointOfInterest)
    }

    func limits() throws -> ExposureLimits {
        let f = try #require(device).activeFormat
        return ExposureLimits(
            minISO: f.minISO, maxISO: f.maxISO, fastestShutter: f.minExposureDuration.seconds,
            slowestShutter: f.maxExposureDuration.seconds)
    }
}

private actor Inbox {
    private(set) var photos: [CapturedPhoto] = []
    private(set) var lenses: [Lens] = []
    func receive(_ event: CaptureEvent) {
        switch event {
        case .photo(.captured(let photo)): photos.append(photo)
        case .device(.ready(let lenses, _)): self.lenses = lenses
        default: break
        }
    }
}

private struct Shot: Codable {
    let name: String, lens: String, stops: Double?
    let width: Int, height: Int
    let attachments: [String: String]
    let before: DeviceReading, after: DeviceReading
    let photoISO: Int?, photoSeconds: Double?
    let baselineExposure: Float?
}

/// One way of setting the exposure, to check a prediction with.
private struct Case {
    let name: String
    let manual: Bool, auto: AutoSettings
    let stops: Double, bias: Float
    let touch: Touch

    enum Touch { case none, tap, hold }

    init(
        _ name: String, manual: Bool = true, auto: AutoSettings = .init(), stops: Double = 0, bias: Float = 0,
        touch: Touch = .none
    ) {
        self.name = name
        self.manual = manual
        self.auto = auto
        self.stops = stops
        self.bias = bias
        self.touch = touch
    }
}

private struct Rig {
    let session: CaptureSession
    let grabber: FrameGrabber
    let inbox: Inbox
    let folder: URL

    /// A preview frame, the photo, and a second frame to show whether the scene moved or its light changed.
    func pair(_ name: String, lens: Lens, stops: Double?) async throws -> Shot {
        let before = try await session.reading()
        let frame = try await grabber.next()
        let taken = await inbox.photos.count
        await session.capturePhoto(
            StillFormat(fileType: .raw, aspect: .fourThree, look: .neutral), whiteBalance: .auto, flash: .off,
            requestedAt: CFAbsoluteTimeGetCurrent())
        for _ in 0..<80 where await inbox.photos.count == taken { try await Task.sleep(for: .milliseconds(100)) }
        try #require(await inbox.photos.count > taken)
        let photo = try #require(await inbox.photos.last)
        let second = try await grabber.next()
        let heic = try #require(
            ReviewImageRenderer().developHEIC(from: photo.data, aspect: .fourThree, crop: .whole, look: .neutral))
        try frame.planes.write(to: folder.appending(path: name + "-a.yuv"))
        try second.planes.write(to: folder.appending(path: name + "-b.yuv"))
        try heic.write(to: folder.appending(path: name + ".heic"))
        return Shot(
            name: name, lens: lens.label, stops: stops, width: frame.width, height: frame.height,
            attachments: frame.attachments, before: before, after: try await session.reading(),
            photoISO: photo.info.iso, photoSeconds: photo.info.exposureSeconds,
            baselineExposure: CIRAWFilter(imageData: photo.data, identifierHint: RAWImage.typeIdentifier)?
                .baselineExposure)
    }

    /// Stops between the brightness `DevelopMatch` gives a frame and the developed photo's.
    func predictionError() async throws -> Float {
        let (predicted, reading) = try await grabber.nextPrediction(meter: session.meter())
        let taken = await inbox.photos.count
        await session.capturePhoto(
            StillFormat(fileType: .raw, aspect: .fourThree, look: .neutral), whiteBalance: .auto, flash: .off,
            requestedAt: CFAbsoluteTimeGetCurrent())
        for _ in 0..<80 where await inbox.photos.count == taken { try await Task.sleep(for: .milliseconds(100)) }
        let photo = try #require(await inbox.photos.last)
        try #require(await inbox.photos.count > taken)
        let heic = try #require(
            ReviewImageRenderer().developHEIC(from: photo.data, aspect: .fourThree, crop: .whole, look: .neutral))
        let now = try await session.reading()
        print(
            "PREDICTED meter \(reading.offset), device \(try await session.rawMeter()), predicted \(predicted), photo \(try Self.average(of: heic)); "
                + "camera ISO \(now.iso) 1/\(1 / now.seconds), "
                + "photo ISO \(photo.info.iso ?? 0) 1/\(1 / (photo.info.exposureSeconds ?? 1)) "
                + "EV \(photo.info.exposureBias ?? 0)")
        return log2(predicted / (try Self.average(of: heic)))
    }

    /// The average brightness of a picture, in linear light.
    private static func average(of heic: Data) throws -> Float {
        let image = try #require(CIImage(data: heic))
        let filter = try #require(CIFilter(name: "CIAreaAverage"))
        filter.setValue(image, forKey: kCIInputImageKey)
        filter.setValue(CIVector(cgRect: image.extent), forKey: kCIInputExtentKey)
        let space = try #require(CGColorSpace(name: CGColorSpace.linearDisplayP3))
        var pixel = [Float](repeating: 0, count: 4)
        CIContext(options: [.workingColorSpace: space]).render(
            try #require(filter.outputImage), toBitmap: &pixel, rowBytes: 16,
            bounds: CGRect(x: 0, y: 0, width: 1, height: 1), format: .RGBAf, colorSpace: space)
        let weights = DevelopMatch.luminanceWeights
        return pixel[0] * weights.x + pixel[1] * weights.y + pixel[2] * weights.z
    }

    /// How long a dialled change takes to show: each frame's mean luma, by seconds since it was asked for.
    func responses(_ tag: String, metered: DeviceReading, within limits: ExposureLimits) async -> [String: [[Double]]] {
        var steps: [String: [[Double]]] = [:]
        for stops in [2.0, -2, 0] {
            _ = grabber.takeMeans()
            let asked = CFAbsoluteTimeGetCurrent()
            await set(metered, movedBy: stops, within: limits)
            try? await Task.sleep(for: .seconds(1))
            steps["\(tag) to \(stops)"] = grabber.takeMeans().map { [$0[0] - asked, $0[1]] }
        }
        return steps
    }

    /// The metered exposure moved by `stops`: by shutter as far as it goes, the rest by ISO.
    func set(_ metered: DeviceReading, movedBy stops: Double, within limits: ExposureLimits) async {
        let wanted = metered.seconds * pow(2, stops)
        let seconds = min(max(wanted, limits.fastestShutter), 0.25)
        let iso = min(max(metered.iso * Float(wanted / seconds), limits.minISO), limits.maxISO)
        await session.applyExposure(iso: iso, shutterDenominator: 1 / seconds)
    }
}

extension CameraTests {
    /// Measures how the preview's frames differ from the plain develop of a photo taken at the same moment.
    /// Results go to the app's Library/Caches/PreviewMatch.
    @Suite("Preview match measurement")
    struct PreviewMatchMeasurement {
        private static let isAsked = ProcessInfo.processInfo.environment["GLINT_MEASURE"] != nil

        @Test(.enabled(if: isAsked, "a measurement, run by hand on a phone"), .timeLimit(.minutes(10)))
        func measure() async throws {
            let folder = URL.cachesDirectory.appending(path: "PreviewMatch")
            try? FileManager.default.removeItem(at: folder)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

            let session = CaptureSession(viewfinder: nil)
            let inbox = Inbox()
            let events = session.events
            let reader = Task { for await event in events { await inbox.receive(event) } }
            defer {
                reader.cancel()
                session.enqueue { $0.setRunning(false) }
            }
            await session.configureAndStart()
            try await Task.sleep(for: .seconds(2))
            let grabber = FrameGrabber()
            let rig = Rig(session: session, grabber: grabber, inbox: inbox, folder: folder)
            var shots: [Shot] = []
            var steps: [String: [[Double]]] = [:]

            for lens in await inbox.lenses where lens.crop == .whole {
                await session.switchLens(to: lens)
                await session.setExposureMode(
                    manual: false, exposure: ManualExposure(iso: 100, shutterDenominator: 60, auto: .init(), bias: 0),
                    kelvin: 5000, keepWhiteBalance: false, manualFocus: nil)
                await session.deliverFrames(to: grabber)
                try await Task.sleep(for: .seconds(2))
                let tag = lens.label.replacingOccurrences(of: "×", with: "x")
                shots.append(try await rig.pair("\(tag)-auto", lens: lens, stops: nil))

                let metered = try await session.reading()
                let limits = try await session.limits()
                await session.setExposureMode(
                    manual: true,
                    exposure: ManualExposure(
                        iso: metered.iso, shutterDenominator: 1 / metered.seconds, auto: .init(), bias: 0),
                    kelvin: 5000, keepWhiteBalance: false, manualFocus: nil)
                try await Task.sleep(for: .seconds(1))
                for stops in [0.0, -3, -2, -1, 1, 2, 3, 0] {
                    await rig.set(metered, movedBy: stops, within: limits)
                    try await Task.sleep(for: .milliseconds(800))
                    let suffix = shots.contains { $0.name == "\(tag)-0.0" } && stops == 0 ? "-again" : ""
                    shots.append(try await rig.pair("\(tag)-\(stops)\(suffix)", lens: lens, stops: stops))
                }
                steps.merge(await rig.responses(tag, metered: metered, within: limits)) { $1 }
            }
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try encoder.encode(shots).write(to: folder.appending(path: "shots.json"))
            try encoder.encode(steps).write(to: folder.appending(path: "steps.json"))
            #expect(!shots.isEmpty)
        }

        /// What `DevelopMatch` predicts for a photo's average against the photo's own, in AUTO, in manual either side
        /// of it, and in program with exposure compensation.
        @Test(.enabled(if: isAsked, "a measurement, run by hand on a phone"), .timeLimit(.minutes(2)))
        func photosAreAsBrightAsPredicted() async throws {
            let session = CaptureSession(viewfinder: nil)
            let inbox = Inbox()
            let events = session.events
            let reader = Task { for await event in events { await inbox.receive(event) } }
            defer {
                reader.cancel()
                session.enqueue { $0.setRunning(false) }
            }
            await session.configureAndStart()
            try await Task.sleep(for: .seconds(2))
            let grabber = FrameGrabber()
            await session.deliverFrames(to: grabber)
            let rig = Rig(session: session, grabber: grabber, inbox: inbox, folder: .temporaryDirectory)
            let metered = try await session.reading()
            let program = AutoSettings(iso: true, shutter: true)
            let iso = AutoSettings(iso: true), shutter = AutoSettings(shutter: true)
            let cases = [
                Case("auto", manual: false), Case("manual -2", stops: -2), Case("manual +1", stops: 1),
                Case("program -2 from manual", auto: program, bias: -2),
                Case("auto shutter -2 from program", auto: shutter, bias: -2),
                Case("auto shutter +1", auto: shutter, bias: 1), Case("program +2", auto: program, bias: 2),
                Case("auto ISO -2 from program", auto: iso, stops: -2, bias: -2), Case("auto ISO 0", auto: iso),
                Case("program -1", auto: program, bias: -1), Case("manual 0 from program"),
                Case("program -2, then a tap", auto: program, bias: -2, touch: .tap),
                Case("program -2, then a long press", auto: program, bias: -2, touch: .hold),
                Case("auto from a long press", manual: false),
            ]
            for each in cases {
                let exposure = ManualExposure(
                    iso: metered.iso, shutterDenominator: 1 / (metered.seconds * pow(2, each.stops)), auto: each.auto,
                    bias: each.bias)
                await session.setExposureMode(
                    manual: each.manual, exposure: exposure, kelvin: 5000, keepWhiteBalance: false, manualFocus: nil)
                if each.touch != .none {
                    try await Task.sleep(for: .seconds(1))
                    let centre = CGPoint(x: 0.5, y: 0.5)
                    if each.touch == .tap {
                        await session.focus(at: centre)
                    } else {
                        await session.holdFocusAndExposure(at: centre, focus: true, exposure: true)
                    }
                }
                try await Task.sleep(for: .seconds(2))
                let error = try await rig.predictionError()
                print("PREDICTED \(each.name): off by \(error) stops")
                #expect(abs(error) < 0.5, "\(each.name)")
                #expect(try await session.compensation() == each.bias, "\(each.name)")
            }
        }
    }
}
