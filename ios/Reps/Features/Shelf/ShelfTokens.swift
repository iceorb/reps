import SwiftUI

/// Shelf-only tokens. The disc label is the one place colour appears (web `labelTexture`);
/// the jewel-case materials come from `case-model.js`.
enum ShelfPalette {
    enum Disc {
        static let field = Color(hex: 0x444180)
        static let stripe = Color(hex: 0xEF7163)
        static let label = Color(hex: 0xEEEFED)
        static let title = Color(hex: 0x343168)
    }

    enum Jewel {
        static let edge = Color(hex: 0xC2C7CA)
        static let edgeShade = Color(hex: 0x6B7075)
        static let glass = Color(hex: 0xD7EDFF)
        static let tray = Color(hex: 0x1F2023)
        static let trayLit = Color(hex: 0x38393D)
        static let well = Color(hex: 0x121214)
        static let lacquer = Color(hex: 0x5C5E61)
        static let lacquerLit = Color(hex: 0xA9ABAE)
        static let side = Color(hex: 0x15161A)
        static let sideLit = Color(hex: 0x3A3D42)
        static let paper = Color(hex: 0xE7E4DB)
        static let paperInk = Color(hex: 0x454185)
        static let glint = Color.white
        static let shadow = Color.black
    }
}

enum ShelfMetrics {
    static let controlHeight: CGFloat = 37
    static let searchWidth: CGFloat = 235
    static let stripCover = CGSize(width: 36, height: 33)
    static let stripLabelMax: CGFloat = 170
    static let minStage: CGFloat = 150
    /// Viewport height the nominal `stageHeight` was designed against (web 41svh / 60svh).
    static let referenceViewport: CGFloat = 680

    /// Stage height for the scroll viewport it sits in: a share of the viewport, so a short
    /// split pane shrinks the stage instead of pushing the strip and cards away.
    static func stageHeight(viewport: CGFloat, nominal: CGFloat, compact: Bool) -> CGFloat {
        let share = nominal / referenceViewport
        let fraction = compact ? min(share, 0.5) : min(share * 1.2, 0.6)
        let ceiling = nominal * (compact ? 1.25 : 1.6)
        return min(max(viewport * fraction, minStage), ceiling)
    }
}

extension View {
    /// Condensed mixed-case song title (web `.case-caption strong`).
    func shelfCaseTitle() -> some View {
        textCase(nil).repsText(.numeral)
    }

    /// Condensed mixed-case label on a cover button (web `.case-spine-caption strong`).
    func shelfStripTitle() -> some View {
        textCase(nil).repsText(.title)
    }
}

#if DEBUG
/// Launch arguments for screenshot runs, e.g. `-ShelfDebugPosition 2.4 -ShelfDebugOpen 0.7`.
enum ShelfDebug {
    private static let defaults = UserDefaults.standard
    static func double(_ key: String) -> Double? {
        defaults.object(forKey: "ShelfDebug" + key) == nil ? nil : defaults.double(forKey: "ShelfDebug" + key)
    }
    static func int(_ key: String) -> Int? { double(key).map { Int($0) } }
    static func string(_ key: String) -> String? { defaults.string(forKey: "ShelfDebug" + key) }
    static func flag(_ key: String) -> Bool { defaults.bool(forKey: "ShelfDebug" + key) }
}
#endif
