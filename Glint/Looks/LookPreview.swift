import CoreGraphics
import CoreImage

/// A test picture to judge a look on: a grey ramp, skin, foliage, sky and primaries, and a sweep of every hue fading
/// to black. It is drawn in Display P3, the colour the camera develops in, and made in code so there is nothing to
/// ship or to license.
enum LookPreview {
    static let width = 360
    static let height = 240

    private static let context = CIContext()
    private static let p3 = CGColorSpace(name: CGColorSpace.displayP3) ?? CGColorSpaceCreateDeviceRGB()

    private static let patches: [[CGFloat]] = [
        [0.87, 0.68, 0.58], [0.55, 0.38, 0.30], [0.25, 0.42, 0.18], [0.45, 0.62, 0.85], [0.46, 0.46, 0.46],
        [0.80, 0.15, 0.12], [0.95, 0.55, 0.15], [0.95, 0.85, 0.20], [0.15, 0.65, 0.70], [0.15, 0.25, 0.70],
        [0.75, 0.20, 0.55], [0.18, 0.18, 0.18],
    ]

    /// The picture as it is, with no look.
    static func original() -> CGImage? { chart() }

    /// The picture with `table` applied the way the camera applies it. Converting a log look's table takes a moment, so
    /// this runs off the main actor.
    @concurrent
    static func applying(_ table: LookTable, in space: InputSpace) async -> CGImage? {
        guard let source = chart() else { return nil }
        let ready = LookBaker.prepared(table, for: space)
        let image = CIImage(cgImage: source).applying(ready.table, in: ready.space)
        return context.createCGImage(
            image, from: CGRect(x: 0, y: 0, width: width, height: height), format: .RGBA8, colorSpace: p3)
    }

    private static func chart() -> CGImage? {
        guard
            let drawing = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: p3,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        // Rows are measured from the bottom: the hue sweep, two rows of patches, the grey ramp.
        for step in 0..<width {
            let hue = CGFloat(step) / CGFloat(width)
            drawing.setFillColor(
                CGColor(colorSpace: p3, components: hueColour(hue) + [1]) ?? CGColor(gray: 0.5, alpha: 1))
            drawing.fill(CGRect(x: step, y: 0, width: 1, height: 60))
        }
        fadeToBlack(drawing, in: CGRect(x: 0, y: 0, width: width, height: 60))
        for (index, patch) in patches.enumerated() {
            let column = index % 6, row = index / 6
            drawing.setFillColor(CGColor(colorSpace: p3, components: patch + [1]) ?? CGColor(gray: 0.5, alpha: 1))
            drawing.fill(CGRect(x: column * 60, y: 60 + (1 - row) * 60, width: 60, height: 60))
        }
        for step in 0..<width {
            let level = CGFloat(step) / CGFloat(width - 1)
            drawing.setFillColor(
                CGColor(colorSpace: p3, components: [level, level, level, 1]) ?? CGColor(gray: level, alpha: 1))
            drawing.fill(CGRect(x: step, y: 180, width: 1, height: 60))
        }
        return drawing.makeImage()
    }

    private static func fadeToBlack(_ drawing: CGContext, in rect: CGRect) {
        let colours = [CGColor(gray: 0, alpha: 0), CGColor(gray: 0, alpha: 0.85)] as CFArray
        guard let gradient = CGGradient(colorsSpace: p3, colors: colours, locations: [0, 1]) else { return }
        drawing.saveGState()
        drawing.clip(to: rect)
        drawing.drawLinearGradient(
            gradient, start: CGPoint(x: 0, y: rect.maxY), end: CGPoint(x: 0, y: rect.minY), options: [])
        drawing.restoreGState()
    }

    /// Full-strength red, green, blue components for a hue from 0 to 1.
    private static func hueColour(_ hue: CGFloat) -> [CGFloat] {
        let sector = hue * 6
        let ramp = 1 - abs(sector.truncatingRemainder(dividingBy: 2) - 1)
        switch Int(sector) {
        case 0: return [1, ramp, 0]
        case 1: return [ramp, 1, 0]
        case 2: return [0, 1, ramp]
        case 3: return [0, ramp, 1]
        case 4: return [ramp, 0, 1]
        default: return [1, 0, ramp]
        }
    }
}
