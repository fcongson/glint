import Foundation
import Testing
import simd

@testable import Glint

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

            try await PreviewMatchRig.run(in: folder) { rig in
                var shots: [MeasuredShot] = []
                var steps: [String: [[Double]]] = [:]

                for lens in await rig.inbox.lenses where lens.crop == .whole {
                    await rig.session.switchLens(to: lens)
                    await rig.session.setExposureMode(
                        manual: false,
                        exposure: ManualExposure(iso: 100, shutterDenominator: 60, auto: .init(), bias: 0),
                        kelvin: 5000, keepWhiteBalance: false, manualFocus: nil)
                    await rig.session.deliverFrames(to: rig.grabber)
                    try await Task.sleep(for: .seconds(2))
                    let tag = lens.label.replacingOccurrences(of: "×", with: "x")
                    shots.append(try await rig.pair("\(tag)-auto", lens: lens, stops: nil))

                    let metered = try await rig.session.reading()
                    let limits = try await rig.session.limits()
                    await rig.session.setExposureMode(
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
        }

        /// The viewfinder's average colour against the photo's, for each of Glint's looks, and how long a look takes
        /// to be ready.
        @Test(.enabled(if: isAsked, "a measurement, run by hand on a phone"), .timeLimit(.minutes(2)))
        func looksAreTheSameInTheViewfinderAsInThePhoto() async throws {
            let tables = LookTables(bundle: .main)
            for time in ["first", "again"] {
                let start = CFAbsoluteTimeGetCurrent()
                _ = ViewfinderLook.values(of: .standard, in: tables)
                print("LOOK-CUBE \(time): \((CFAbsoluteTimeGetCurrent() - start) * 1000) ms")
            }
            try await PreviewMatchRig.run { rig in
                for look in Look.builtIn {
                    let (viewfinder, photo) = try await rig.colours(with: look)
                    print("LOOK \(look.name): viewfinder \(viewfinder), photo \(photo)")
                    #expect(abs(viewfinder - photo).max() < 30, "\(look.name)")
                }
            }
        }

        /// What `DevelopMatch` predicts for a photo's average against the photo's own, in AUTO, in manual either side
        /// of it, and in program with exposure compensation.
        @Test(.enabled(if: isAsked, "a measurement, run by hand on a phone"), .timeLimit(.minutes(2)))
        func photosAreAsBrightAsPredicted() async throws {
            try await PreviewMatchRig.run { rig in
                let metered = try await rig.session.reading()
                let program = AutoSettings(iso: true, shutter: true)
                let iso = AutoSettings(iso: true), shutter = AutoSettings(shutter: true)
                let cases = [
                    ExposureCase("auto", manual: false), ExposureCase("manual -2", stops: -2),
                    ExposureCase("manual +1", stops: 1),
                    ExposureCase("program -2 from manual", auto: program, bias: -2),
                    ExposureCase("auto shutter -2 from program", auto: shutter, bias: -2),
                    ExposureCase("auto shutter +1", auto: shutter, bias: 1),
                    ExposureCase("program +2", auto: program, bias: 2),
                    ExposureCase("auto ISO -2 from program", auto: iso, stops: -2, bias: -2),
                    ExposureCase("auto ISO 0", auto: iso),
                    ExposureCase("program -1", auto: program, bias: -1), ExposureCase("manual 0 from program"),
                    ExposureCase("program -2, then a tap", auto: program, bias: -2, touch: .tap),
                    ExposureCase("program -2, then a long press", auto: program, bias: -2, touch: .hold),
                    ExposureCase("auto from a long press", manual: false),
                ]
                for each in cases {
                    let exposure = ManualExposure(
                        iso: metered.iso, shutterDenominator: 1 / (metered.seconds * pow(2, each.stops)),
                        auto: each.auto,
                        bias: each.bias)
                    await rig.session.setExposureMode(
                        manual: each.manual, exposure: exposure, kelvin: 5000, keepWhiteBalance: false, manualFocus: nil
                    )
                    if each.touch != .none {
                        try await Task.sleep(for: .seconds(1))
                        let centre = CGPoint(x: 0.5, y: 0.5)
                        if each.touch == .tap {
                            await rig.session.focus(at: centre)
                        } else {
                            await rig.session.holdFocusAndExposure(at: centre, focus: true, exposure: true)
                        }
                    }
                    try await Task.sleep(for: .seconds(2))
                    let error = try await rig.predictionError()
                    print("PREDICTED \(each.name): off by \(error) stops")
                    #expect(abs(error) < 0.5, "\(each.name)")
                    #expect(try await rig.session.compensation() == each.bias, "\(each.name)")
                }
            }
        }
    }
}
