import SwiftUI

/// Design tokens from the web CSS. Nothing outside `Design/` should name a color, size or radius.
enum Theme {
    // MARK: Color — monochrome only, no accent.
    static let stage = Color(hex: 0x000000)
    static let body = Color(hex: 0x000000)
    static let panel = Color(hex: 0x0E0E0E)
    static let panelRaised = Color(hex: 0x191919)
    static let tabPaper = Color(hex: 0x0C0C0C)
    static let paper = Color(hex: 0x080808)
    static let border = Color(hex: 0x333333)
    static let borderStrong = Color(hex: 0x575757)
    static let borderBright = Color(hex: 0xAAAAAA)
    static let muted = Color(hex: 0xADADAD)
    static let ink = Color(hex: 0xEBEBEB)
    /// The web's `--indigo`: the brightest ink, used for emphasis and the primary fill.
    static let inkBright = Color(hex: 0xECECE8)
    static let primaryFill = Color(hex: 0xDDDDDD)
    static let onPrimary = Color(hex: 0x111111)
    static let track = Color(hex: 0x2C2C2C)
    static let trackOnLight = Color(hex: 0x3A3A3A)
    static let danger = Color(hex: 0xFFA8A8)
    static let scrim = Color(hex: 0x070707).opacity(0.6)

    /// Practice calendar from no time logged to thirty minutes or more.
    static let heat: [Color] = [0x30322C, 0x515746, 0x7E8966, 0xAAB08A, 0xDCC486].map { Color(hex: $0) }

    enum Pattern {
        static let background = Color(hex: 0x070707)
        static let dot = Color(hex: 0xE3E3E3)
        static let square = Color(hex: 0x737373)
    }

    enum Wave {
        static let line = Color(hex: 0xE3E3E3)
        /// Wave height while paused or idle, as a share of full height.
        static let restAmplitude: Double = 0.16
        static let easeRate: Double = 5
        static let settleSeconds: Double = 1.4
        static let bandFloor: Double = 0.35
        static let glowRadius: CGFloat = 7
        static let beadRadius: CGFloat = 3.5
    }

    enum Diagram {
        static let line = Color(hex: 0x8D8D8D)
        static let label = Color(hex: 0xC6C6C6)
        static let dot = Color(hex: 0xDEDEDE)
        static let dotLabel = Color(hex: 0x111111)
    }

    // MARK: Spacing
    enum Spacing {
        static let xxs: CGFloat = 2
        static let xs: CGFloat = 4
        static let s: CGFloat = 8
        static let m: CGFloat = 12
        static let l: CGFloat = 16
        static let xl: CGFloat = 20
        static let xxl: CGFloat = 24
        static let xxxl: CGFloat = 32
        /// Gap between cards (web `.studio-grid` / `.jr-top` gaps).
        static let cardGap: CGFloat = 16
        static let cardPadding = EdgeInsets(top: 16, leading: 19, bottom: 16, trailing: 19)
    }

    // MARK: Shape
    enum Radius {
        static let card: CGFloat = 10
        static let control: CGFloat = 9
        static let chip: CGFloat = 7
        static let small: CGFloat = 4
        static let cover: CGFloat = 6
        static let pill: CGFloat = 22
    }

    enum Stroke {
        static let hairline: CGFloat = 1
        static let focus: CGFloat = 2
    }

    // MARK: Sizes
    enum Size {
        static let minTouch: CGFloat = 44
        /// Height the tab bar and the session accessory can take at the bottom of a screen.
        static let floatingChrome: CGFloat = 120
        static let buttonHeight: CGFloat = 41
        static let iconButton: CGFloat = 34
        static let icon: CGFloat = 18
        static let iconSmall: CGFloat = 13
        static let track: CGFloat = 4
        static let patternStrip: CGFloat = 39
        static let patternStripCompact: CGFloat = 24
        /// Square − / + stepper key (web `.pt-step` on coarse pointers).
        static let stepButton: CGFloat = 35
        static let fieldHeight: CGFloat = 46
        static let menuPillHeight: CGFloat = 31
        static let rowMinHeight: CGFloat = 57
        static let swipeActionWidth: CGFloat = 76
        static let coverThumb: CGFloat = 57
        static let coverSmall: CGFloat = 35
        static let bannerCover: CGFloat = 85
        static let shelfStage: CGFloat = 280
        static let shelfStageTall: CGFloat = 400
    }

    // MARK: Layout — window-width classes, never device idiom.
    enum Layout {
        /// Below this content width the layout is `.compact` (phone and narrow split panes).
        static let regularMinWidth: CGFloat = 600
        /// At or above this width the layout is `.wide` (the web's desktop arrangement).
        static let wideMinWidth: CGFloat = 1000
        /// Two-column screens stop growing here and centre.
        static let maxContentWidth: CGFloat = 1180
        static let gutterCompact: CGFloat = 16
        static let gutterRegular: CGFloat = 24
        static let gutterWide: CGFloat = 40
        /// Secondary column share in two-column layouts (web `minmax(245px, 32.4%)`).
        static let secondaryColumnRatio: CGFloat = 0.324
        static let secondaryColumnMin: CGFloat = 245
    }

    // MARK: Motion
    enum Motion {
        static let pressDown = Animation.spring(duration: 0.12, bounce: 0)
        static let pressUp = Animation.spring(duration: 0.38, bounce: 0.45)
        static let reflow = Animation.spring(duration: 0.35, bounce: 0.1)
        /// Fast follow for things that track a finger.
        static let track = Animation.interactiveSpring(duration: 0.16, extraBounce: 0.05)
        /// Numbers rolling to a new value.
        static let roll = Animation.snappy(duration: 0.45)
        /// One item landing in a staggered group.
        static let land = Animation.spring(duration: 0.42, bounce: 0.28)
        static let fade = Animation.easeOut(duration: 0.2)
        static let staggerStep: TimeInterval = 0.04
        static let toastLifetime: Duration = .seconds(5)
        /// Hold-to-repeat keys: wait, then repeat from `start`, each gap `decay` of the last, down to `floor`.
        static let holdRepeatDelay: TimeInterval = 0.38
        static let holdRepeatStart: TimeInterval = 0.11
        static let holdRepeatFloor: TimeInterval = 0.028
        static let holdRepeatDecay = 0.9
        static let pressedScale: CGFloat = 0.96
        static let pressedOpacity: Double = 0.78
        /// Frame interval for the small animated graphics that follow playback (web draws every 55 ms).
        static let patternFrame: TimeInterval = 0.055

        /// `animation` normally, a plain fade under Reduce Motion.
        static func reduced(_ animation: Animation, reduce: Bool) -> Animation { reduce ? fade : animation }
    }
}

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255,
                  opacity: opacity)
    }
}
