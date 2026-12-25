import CoreGraphics
import Foundation

/// The colour a look's table expects to be given. A table made for sRGB photos or for Log video is only right when
/// fed that, and a wrong choice gives wrong colours with no error, so each look says which it wants and the photo is
/// converted into it before the lookup, and back out after.
enum InputSpace: String, Sendable, Codable, CaseIterable {
    /// An ordinary display-referred table, such as most photo and Rec.709 video LUTs.
    case srgb
    /// What Glint's own looks are graded in: the developed photo as it is, in Display P3.
    case glintNeutral
    /// Fujifilm's F-Log2 video looks: F-Log2 in, Rec.709 out. Converted into an ordinary table by `LookBaker`.
    case fLog2

    /// The question the choice answers, over the options wherever a look's space is set.
    static let heading = "This LUT expects"

    var name: String {
        switch self {
        case .glintNeutral: "Glint photo (P3)"
        case .srgb: "sRGB / Rec.709"
        case .fLog2: "F-Log2 (Fujifilm)"
        }
    }

    /// A line for the import sheet, saying what the choice means.
    var explanation: String {
        switch self {
        case .glintNeutral: "For looks made on Glint's own photos. Keeps the full Display P3 colour range."
        case .srgb:
            "For ordinary photo and Rec.709 video LUTs. Colours outside sRGB are brought inside it, so the most saturated P3 colours are lost."
        case .fLog2:
            "For Fujifilm's F-Log2 LUTs, such as the ETERNA, PROVIA and Velvia looks. The photo is treated as F-Log2 footage."
        }
    }

    /// Whether the table is made for a log curve, so must be converted before it can be applied.
    var isLog: Bool { self == .fLog2 }

    /// The space the table is read in. Core Image converts the photo into it, looks the colour up, and converts the
    /// result back. A log look's converted table is read as Display P3.
    var colorSpace: CGColorSpace {
        let name = self == .srgb ? CGColorSpace.sRGB : CGColorSpace.displayP3
        return CGColorSpace(name: name) ?? CGColorSpaceCreateDeviceRGB()
    }

    /// The space a file looks made for, from its header comments and its name: Fujifilm's F-Log2 files say
    /// "F-Log2 to ..." and are named "FLog2_to_...". F-Log2C files are for a different gamut, so are not matched.
    static func guess(fromText text: String, fileName: String) -> InputSpace {
        let header = text.prefix(1_000)
        let pattern = /F-?Log2[ _]to/.ignoresCase()
        let matches = header.firstMatch(of: pattern) != nil || fileName.firstMatch(of: pattern) != nil
        return matches ? .fLog2 : .srgb
    }
}
