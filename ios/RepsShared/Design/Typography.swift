import CoreText
import SwiftUI
import UIKit

/// Bundled typefaces: Barlow Condensed SemiBold (titles, labels, numerals) and Instrument Sans
/// (variable 400–700, body). Both SIL OFL; licenses sit beside the font files.
enum Typography {
    static let condensedFamily = "Barlow Condensed"
    static let condensedPostScript = "BarlowCondensed-SemiBold"
    static let bodyFamily = "Instrument Sans"

    private static let fontFiles = ["BarlowCondensed-SemiBold", "InstrumentSans"]

    /// Registers the bundled fonts for this process. Call once at launch.
    static func registerFonts() {
        for name in fontFiles {
            guard let url = Bundle.main.url(forResource: name, withExtension: "ttf") else { continue }
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
    }

    /// Raw ASCII tab, where columns must line up.
    static let tabMono = Font.system(.footnote, design: .monospaced)

    /// Labels inside drawn diagrams, sized in diagram units.
    static func diagram(size: CGFloat, bold: Bool = false) -> Font {
        .system(size: size, weight: bold ? .bold : .regular)
    }

    /// UIKit font for places SwiftUI cannot style (tab bar appearance).
    static func uiCondensed(size: CGFloat) -> UIFont {
        UIFont(name: condensedPostScript, size: size) ?? .systemFont(ofSize: size, weight: .semibold)
    }
}

/// Every text style in the app. Sizes come from the web CSS at mobile width; all scale with
/// Dynamic Type relative to `relativeTo`.
enum RepsTextStyle {
    /// Page title, e.g. PRACTICE JOURNAL (`#world h1`).
    case pageTitle
    /// Song name in the banner (`.song-info h2`).
    case display
    /// Card and panel titles (`.card-header h2`).
    case title
    /// Small spaced capitals: date eyebrow, kickers (`.page-eyebrow`).
    case eyebrow
    /// Stat labels, tab-ish captions (`.jr-stats span`).
    case label
    /// Big practice total (`.jr-total`).
    case numeralHero
    /// Timer clock (`.pt-clock`).
    case numeralLarge
    /// Stats, BPM (`.jr-stats strong`).
    case numeral
    case body
    case bodyStrong
    case callout
    case caption
    case button

    var isCondensed: Bool {
        switch self {
        case .pageTitle, .display, .title, .eyebrow, .label, .numeralHero, .numeralLarge, .numeral: true
        case .body, .bodyStrong, .callout, .caption, .button: false
        }
    }

    var size: CGFloat {
        switch self {
        case .pageTitle: 28
        case .display: 36
        case .title: 17
        case .eyebrow: 13
        case .label: 14
        case .numeralHero: 56
        case .numeralLarge: 48
        case .numeral: 25
        case .body: 16
        case .bodyStrong: 16
        case .callout: 14
        case .caption: 12.5
        case .button: 14
        }
    }

    /// Letter-spacing in em, as the CSS writes it.
    var trackingEm: CGFloat {
        switch self {
        case .pageTitle: 0.075
        case .display: 0.035
        case .title, .label: 0.085
        case .eyebrow: 0.14
        case .numeralHero, .numeralLarge, .numeral: 0.025
        case .body, .bodyStrong, .callout, .caption, .button: 0
        }
    }

    var isUppercase: Bool {
        switch self {
        case .pageTitle, .display, .title, .eyebrow, .label: true
        default: false
        }
    }

    var usesMonospacedDigits: Bool {
        switch self {
        case .numeralHero, .numeralLarge, .numeral: true
        default: false
        }
    }

    var weight: Font.Weight {
        switch self {
        case .bodyStrong, .button: .semibold
        default: .regular
        }
    }

    var relativeTo: Font.TextStyle {
        switch self {
        case .pageTitle: .title
        case .display: .largeTitle
        case .title: .headline
        case .eyebrow, .label: .subheadline
        case .numeralHero, .numeralLarge: .largeTitle
        case .numeral: .title2
        case .body, .bodyStrong: .body
        case .callout, .button: .callout
        case .caption: .caption
        }
    }

    var font: Font {
        let base = isCondensed
            ? Font.custom(Typography.condensedPostScript, size: size, relativeTo: relativeTo)
            : Font.custom(Typography.bodyFamily, size: size, relativeTo: relativeTo).weight(weight)
        return usesMonospacedDigits ? base.monospacedDigit() : base
    }
}

extension View {
    /// Applies font, tracking and case for a `RepsTextStyle`.
    func repsText(_ style: RepsTextStyle) -> some View {
        font(style.font)
            .tracking(style.trackingEm * style.size)
            .textCase(style.isUppercase ? .uppercase : nil)
    }
}
