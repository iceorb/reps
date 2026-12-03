import SwiftUI

/// Practice-room measurements from tabs.css / playback.css / style.css that `Theme` does not
/// carry yet. Colors and radii still come from `Theme`.
enum PracticeMetrics {
    /// The drawn staff, in points at scale 1 (web rem × 16).
    enum Staff {
        static let gutter: CGFloat = 23
        static let chordRow: CGFloat = 24.8
        static let chordInset: CGFloat = 2.4
        static let stringRow: CGFloat = 16
        static let fretSize: CGFloat = 13.68
        static let chordSize: CGFloat = 13
        static let nameSize: CGFloat = 12
        /// Fret text sits 0.3em left of its column with 0.11em of knocked-out padding.
        static let fretShiftEm: CGFloat = 0.3
        static let fretPadEm: CGFloat = 0.11
        /// Narrowest a column may get before the system scrolls (web `width * 4.5 + 20`).
        static let columnMin: CGFloat = 4.5
        static let minPadding: CGFloat = 20
        static let systemGap: CGFloat = 28
        static let systemGapCompact: CGFloat = 21.6
        static let cursorWidth: CGFloat = 2
        static let cursorOverhang: CGFloat = 4
        static let cursorTrail: CGFloat = 14
        /// The cursor keeps this margin from the trailing edge before the system scrolls on.
        static let scrollMargin: CGFloat = 12
        static let scrollLead: CGFloat = 0.2
        static let edgeFade: CGFloat = 18
        static let textLineSpacing: CGFloat = 5
        /// Largest Dynamic Type growth the staff follows; beyond it rows would stop fitting.
        static let maxTypeScale: CGFloat = 1.7
        static let popSeconds: Double = 0.3
        static let popScale: CGFloat = 0.2
    }

    enum Viewer {
        /// Web `#score{max-height:485px}`.
        static let maxScoreHeight: CGFloat = 485
        static let minSheetHeight: CGFloat = 200
        static let pdfHeight: CGFloat = 440
        static let sheetInsets = EdgeInsets(top: 17, leading: 20, bottom: 21, trailing: 20)
        static let sheetInsetsCompact = EdgeInsets(top: 17, leading: 15, bottom: 21, trailing: 15)
        static let sectionInsets = EdgeInsets(top: 14, leading: 19, bottom: 14, trailing: 19)
        static let captionGap: CGFloat = 16
        static let slide: CGFloat = 26
    }

    enum Transport {
        static let stripHeight: CGFloat = 54
        static let stripTop: CGFloat = 9
        static let stripBottom: CGFloat = 4
        static let rowHeight: CGFloat = 54
        static let disc: CGFloat = 32
        static let discIcon: CGFloat = 17
        static let optionGap: CGFloat = 13.6
        static let dividerHeight: CGFloat = 14
        static let chevron: CGFloat = 13.6
    }

    enum Focus {
        static let staffScaleCompact: CGFloat = 1.3
        static let staffScaleRegular: CGFloat = 1.55
        static let staffScaleWide: CGFloat = 1.8
        static let barHeight: CGFloat = 56
        static let playIcon: CGFloat = 22
        static let barGap: CGFloat = 10
    }

    enum Banner {
        static let insets = EdgeInsets(top: 18, leading: 20, bottom: 18, trailing: 20)
        static let coverCompact: CGFloat = 72
        /// Below this container width (slim split panes) the cover drops to thumbnail size.
        static let narrowWidth: CGFloat = 370
        static let menuWidth: CGFloat = 34
        static let playBadge: CGFloat = 22
        /// How far the transport row lifts into the header's inset, and its gap above the rule.
        static let transportLift: CGFloat = 10
        static let transportBottom: CGFloat = 6
        static let factPadding: CGFloat = 10
        static let barHeights: [CGFloat] = [5, 12, 8, 14]
        static let barWidth: CGFloat = 2.4
        static let barGap: CGFloat = 2.5
        static let barsHeight: CGFloat = 15
    }

    enum Chords {
        static let figureWidth: CGFloat = 82
        static let gap: CGFloat = 9
        /// How long a tapped diagram stays lit, roughly the strum's audible body.
        static let ringSeconds: Double = 0.9
    }

    enum Notes {
        static let saveDelay: Duration = .milliseconds(400)
        static let minHeight: CGFloat = 44
    }
}

extension Typography {
    /// Fixed-pitch face for the drawn staff, sized in staff units.
    static func staff(size: CGFloat, weight: Font.Weight = .medium) -> Font {
        .system(size: size, weight: weight, design: .monospaced)
    }

    /// Raw tab text between systems (web `.fr-tab-original`, .875rem).
    static let tabText = Font.system(.subheadline, design: .monospaced)
}

/// Hairline between the stacked parts of the tab viewer (web `border-top`).
struct PracticeRule: View {
    var body: some View {
        Rectangle().fill(Theme.border).frame(height: Theme.Stroke.hairline)
    }
}

extension Song {
    /// Beats and unit of `meter`; anything unreadable counts as 4/4, as the web does.
    var meterParts: (beats: Int, unit: Int) {
        let parts = meter.split(separator: "/").compactMap { Int($0) }
        guard parts.count == 2, (1...99).contains(parts[0]), (1...99).contains(parts[1]) else { return (4, 4) }
        return (parts[0], parts[1])
    }

    /// "Standard tuning", "Drop D tuning" (web `buildPractice`).
    var tuningLabel: String {
        tuning.lowercased().hasSuffix("tuning") ? tuning : tuning + " tuning"
    }
}
