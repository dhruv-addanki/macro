import SwiftUI

enum MacroTypography {
    enum Weight: String {
        case regular = "Regular"
        case medium = "Medium"
        case semibold = "SemiBold"
        case bold = "Bold"
    }

    static func text(_ size: CGFloat, weight: Weight = .regular, relativeTo style: Font.TextStyle = .body) -> Font {
        .custom("HankenGrotesk-\(weight == .bold ? Weight.semibold.rawValue : weight.rawValue)", size: size, relativeTo: style)
    }

    static func mono(_ size: CGFloat, weight: Weight = .regular) -> Font {
        .custom("JetBrainsMono-\(weight == .semibold ? Weight.bold.rawValue : weight.rawValue)", size: size, relativeTo: .caption)
    }
}
