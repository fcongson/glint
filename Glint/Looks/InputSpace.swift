import CoreGraphics

/// The colour a look's table expects to be given. A table made for sRGB photos or for Log video is only right when
/// fed that, and a wrong choice gives wrong colours with no error, so each look says which it wants and the photo is
/// converted into it before the lookup, and back out after.
enum InputSpace: String, Sendable, Codable, CaseIterable {
    /// What Glint's own looks are graded in: the developed photo as it is, in Display P3.
    case glintNeutral
    /// An ordinary display-referred table, such as most photo and Rec.709 video LUTs.
    case srgb

    var name: String {
        switch self {
        case .glintNeutral: "Glint neutral"
        case .srgb: "sRGB / Rec.709"
        }
    }

    /// A line for the import sheet, saying what the choice means.
    var explanation: String {
        switch self {
        case .glintNeutral: "For looks made on Glint's own photos. Keeps the full Display P3 colour range."
        case .srgb:
            "For ordinary photo and Rec.709 video LUTs. Colours outside sRGB are brought inside it, so the most saturated P3 colours are lost."
        }
    }

    /// The space the table is read in. Core Image converts the photo into it, looks the colour up, and converts the
    /// result back.
    var colorSpace: CGColorSpace {
        let name = self == .srgb ? CGColorSpace.sRGB : CGColorSpace.displayP3
        return CGColorSpace(name: name) ?? CGColorSpaceCreateDeviceRGB()
    }
}
