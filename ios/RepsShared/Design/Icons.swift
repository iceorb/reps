import SwiftUI
import UIKit

/// The web's line icons (icons.js, practice-tools.js, browse.js, playback.js) drawn from the
/// same path data: 24-unit grid, 1.65 stroke, round caps.
enum RepsIcon: String, CaseIterable, Sendable {
    case studio, library, shelf, chart, upload, tab, pin, target, edit, harddrive, chevronUpDown
    case tuning, capo, tempo, more, expand, shrink, note, noteMusic, check, close, download, file
    case timer, metronome, play, pause, stop, adjust, minus, plus
    case search, trash, clock, sessions, days, music, chevron, loop, person, tuner
    case back10, forward10, link

    fileprivate enum Part {
        case stroke(String)
        case fill(String)
        case circle(CGFloat, CGFloat, CGFloat, filled: Bool = false)
        case ellipse(CGFloat, CGFloat, CGFloat, CGFloat)
        case rect(CGFloat, CGFloat, CGFloat, CGFloat, radius: CGFloat = 0, filled: Bool = false)
    }

    fileprivate var viewBox: CGFloat { self == .loop ? 22 : 24 }

    fileprivate var parts: [Part] {
        switch self {
        case .studio: [.stroke("M3 10v4m4-8v12m5-16v20m5-16v12m4-8v4")]
        case .library: [.rect(3, 4, 4, 16, radius: 1), .stroke("M10 4v16m4-15 4-1 4 15-4 1z")]
        case .shelf: [.rect(3, 4, 4, 16, radius: 1), .rect(8.5, 4, 4, 16, radius: 1), .stroke("m14.5 5 3.5-1 3.5 15-3.5 1z")]
        case .chart: [.stroke("M3.5 19.5h17M6 15v-4m6 4V5m6 10V8")]
        case .upload: [.stroke("M12 15V3m-4.5 4.5L12 3l4.5 4.5M4 14v4.5A2.5 2.5 0 0 0 6.5 21h11a2.5 2.5 0 0 0 2.5-2.5V14")]
        case .tab: [.rect(3, 4.5, 18, 15, radius: 2.2), .stroke("M6.5 9h11m-11 5.5h11M9.5 7.5v3m5 2v3")]
        case .pin: [.stroke("m8.8 3.5 11.7 6.2-3.2 1.1-2.7 4.9-1 3.3-7.9-4.2 2.6-2.4 2.6-4.9zM9.5 17l-2.8 5")]
        case .target: [.circle(12, 12, 8.8), .circle(12, 12, 4.7), .circle(12, 12, 0.9)]
        case .edit: [.stroke("m13.2 6.8 4 4m-12.4 8.4 4.6-.8L20 7.8a2.8 2.8 0 0 0-4-4L5.4 14.4z")]
        case .harddrive: [.stroke("M5.5 6h13l3 9v3.5a1 1 0 0 1-1 1h-17a1 1 0 0 1-1-1V15zM3 15h18m-4 2h1")]
        case .chevronUpDown: [.stroke("m8 9 4-4 4 4m-8 6 4 4 4-4")]
        case .tuning: [.stroke("M4 6h7m4 0h5M4 12h2m5 0h9M4 18h9m5 0h2"), .circle(13, 6, 2), .circle(8.5, 12, 2), .circle(15.5, 18, 2)]
        case .capo: [.stroke("m5 17 8-13 4 2-8 13zm5-4 6 5 3-1M9 18l4 3")]
        case .tempo: [.stroke("M5 20 10 4h4l5 16zM12 15l7-9M7 17h10")]
        case .more: [.circle(5, 12, 1.15, filled: true), .circle(12, 12, 1.15, filled: true), .circle(19, 12, 1.15, filled: true)]
        case .expand: [.stroke("M9 4H4v5m11-5h5v5M4 15v5h5m11-5v5h-5")]
        case .shrink: [.stroke("M4 9h5V4m6 0v5h5M4 15h5v5m6 0v-5h5")]
        case .note: [.stroke("M6.5 3.5h11a2 2 0 0 1 2 2v11l-4 4h-9a2 2 0 0 1-2-2v-13a2 2 0 0 1 2-2zm3 5h6m-6 4h5m.5 8v-5h4.5")]
        case .noteMusic: [.stroke("M10 17V6l9-2v11M10 9l9-2"), .ellipse(7.3, 17.7, 2.8, 2), .ellipse(16.3, 15.7, 2.8, 2)]
        case .check: [.stroke("m4.5 12 5 5 10-10")]
        case .close: [.stroke("m6 6 12 12m0-12L6 18")]
        case .download: [.stroke("M12 3v12m-4-4 4 4 4-4M4 16v3.5A1.5 1.5 0 0 0 5.5 21h13a1.5 1.5 0 0 0 1.5-1.5V16")]
        case .file: [.stroke("M5 3h9l5 5v13H5zM14 3v6h5M8 14h8")]
        case .timer: [.circle(12, 14, 7.3), .stroke("M12 10v4l2.5 1.5M9.5 2.5h5M12 3v3m5.3 2 1.9-1.9")]
        case .metronome: [.stroke("M8 3h5l5 17H4L8 3Z"), .stroke("m10.2 16.7 7.6-11.3M15.8 5.3l2.7 1.8M7 17h5")]
        case .play: [.fill("m8 5 10 7-10 7Z")]
        case .pause: [.fill("M7 5h4v14H7zM14 5h4v14h-4z")]
        case .stop: [.rect(6.5, 6.5, 11, 11, radius: 1.5, filled: true)]
        case .adjust: [.stroke("M4 7h8m4 0h4M4 17h3m4 0h9"), .circle(14, 7, 2), .circle(9, 17, 2)]
        case .minus: [.stroke("M5 12h14")]
        case .plus: [.stroke("M5 12h14M12 5v14")]
        case .search: [.circle(10.8, 10.8, 6.8), .stroke("m16 16 4.6 4.6")]
        case .trash: [.stroke("M4.5 7h15M9 7V4.5h6V7m-9 0 1 13h10l1-13M10 10v7m4-7v7")]
        case .clock: [.circle(12, 13, 8.5), .stroke("M12 8v5l3.5 2")]
        case .sessions: [.rect(3.5, 5, 17, 16, radius: 2), .stroke("M7.5 3v4m9-4v4m-13 3.5h17m-12 4h2m2.5 0h2")]
        case .days: [.stroke("M3 19h18M6 15v-4m4.5 4V5m4.5 10V9m4 6v-3")]
        case .music: [.stroke("M9 17V6l10-2v10"), .ellipse(6, 17.5, 3, 2.5), .ellipse(16, 14.5, 3, 2.5)]
        case .chevron: [.stroke("m7.3 9.5 4.7 4.7 4.7-4.7")]
        case .loop: [.stroke("m15 3 4 4-4 4M19 7H7a4 4 0 0 0-4 4m4 8-4-4 4-4M3 15h12a4 4 0 0 0 4-4")]
        case .person: [.circle(12, 8.3, 3.9), .stroke("M4.5 20.5c.9-3.9 3.9-6.1 7.5-6.1s6.6 2.2 7.5 6.1")]
        case .tuner: [.stroke("M9 3v6.5a3 3 0 0 0 6 0V3M12 12.5V18M5 4.5c-.9 1.6-.9 3.4 0 5M19 4.5c.9 1.6.9 3.4 0 5"), .circle(12, 19.8, 1.8)]
        case .back10: [.stroke("M3 12a9 9 0 1 0 9-9 9.75 9.75 0 0 0-6.74 2.74L3 8M3 3v5h5M8.6 10.6l1.5-1.2v6"), .ellipse(14.3, 12.4, 1.9, 3)]
        case .forward10: [.stroke("M21 12a9 9 0 1 1-9-9c2.52 0 4.93 1 6.74 2.74L21 8M21 3v5h-5M8.6 10.6l1.5-1.2v6"), .ellipse(14.3, 12.4, 1.9, 3)]
        case .link: [.stroke("M10 13a5 5 0 0 0 7.54.54l3-3a5 5 0 0 0-7.07-7.07l-1.72 1.71M14 11a5 5 0 0 0-7.54-.54l-3 3a5 5 0 0 0 7.07 7.07l1.71-1.71")]
        }
    }

    /// Stroked outline and filled area in a unit-less `viewBox` grid.
    fileprivate var paths: (stroke: Path, fill: Path) {
        var stroke = Path(), fill = Path()
        for part in parts {
            switch part {
            case .stroke(let d): stroke.addPath(SVGPath.path(d))
            case .fill(let d): fill.addPath(SVGPath.path(d))
            case let .circle(cx, cy, r, filled):
                let shape = Path(ellipseIn: CGRect(x: cx - r, y: cy - r, width: 2 * r, height: 2 * r))
                if filled { fill.addPath(shape) } else { stroke.addPath(shape) }
            case let .ellipse(cx, cy, rx, ry):
                stroke.addPath(Path(ellipseIn: CGRect(x: cx - rx, y: cy - ry, width: 2 * rx, height: 2 * ry)))
            case let .rect(x, y, w, h, radius, filled):
                let shape = Path(roundedRect: CGRect(x: x, y: y, width: w, height: h), cornerRadius: radius)
                if filled { fill.addPath(shape) } else { stroke.addPath(shape) }
            }
        }
        return (stroke, fill)
    }

    static let strokeWidth: CGFloat = 1.65

    /// Template image for system chrome (tab bar items).
    func uiImage(pointSize: CGFloat = 24) -> UIImage {
        let (stroke, fill) = paths
        let scale = pointSize / viewBox
        let format = UIGraphicsImageRendererFormat.preferred()
        let image = UIGraphicsImageRenderer(size: CGSize(width: pointSize, height: pointSize), format: format).image { context in
            let cg = context.cgContext
            cg.scaleBy(x: scale, y: scale)
            cg.setLineWidth(Self.strokeWidth)
            cg.setLineCap(.round)
            cg.setLineJoin(.round)
            cg.setStrokeColor(UIColor.black.cgColor)
            cg.setFillColor(UIColor.black.cgColor)
            cg.addPath(fill.cgPath); cg.fillPath()
            cg.addPath(stroke.cgPath); cg.strokePath()
        }
        return image.withRenderingMode(.alwaysTemplate)
    }

    var image: Image { Image(uiImage: uiImage()) }
}

/// Draws a `RepsIcon` in the current foreground style, sized by the frame (default 18pt,
/// scaled with Dynamic Type).
struct RepsIconView: View {
    let icon: RepsIcon
    var size: CGFloat = Theme.Size.icon
    @ScaledMetric private var scale: CGFloat = 1

    init(_ icon: RepsIcon, size: CGFloat = Theme.Size.icon) {
        self.icon = icon
        self.size = size
    }

    var body: some View {
        Canvas { context, canvasSize in
            let (stroke, fill) = icon.paths
            let factor = min(canvasSize.width, canvasSize.height) / icon.viewBox
            let transform = CGAffineTransform(scaleX: factor, y: factor)
            context.fill(fill.applying(transform), with: .foreground)
            context.stroke(stroke.applying(transform), with: .foreground,
                           style: StrokeStyle(lineWidth: RepsIcon.strokeWidth * factor, lineCap: .round, lineJoin: .round))
        }
        .frame(width: size * scale, height: size * scale)
        .accessibilityHidden(true)
    }
}

/// The Reps pick logo (assets/pick.svg).
struct PickMark: View {
    var size: CGFloat = 26

    var body: some View {
        Canvas { context, canvasSize in
            let factor = canvasSize.width / 48
            let scale = CGAffineTransform(scaleX: factor, y: factor)
            context.fill(SVGPath.path("M5 12C9 2 34 1 42 9c8 9-7 30-17 36C16 47 1 23 5 12Z").applying(scale), with: .color(Theme.ink))
            let rotate = CGAffineTransform(translationX: 24, y: 22).rotated(by: 28 * .pi / 180).translatedBy(x: -24, y: -22)
            context.stroke(SVGPath.path("M16 18v10m6-17v20m6-22v18m6-12v8").applying(rotate).applying(scale),
                           with: .color(Theme.body), style: StrokeStyle(lineWidth: 3.4 * factor, lineCap: .round))
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}
