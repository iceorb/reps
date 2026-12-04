import SwiftUI

/// Sizes used only by the music player's views.
enum MusicMetrics {
    static let accessoryCover: CGFloat = 28
    static let accessoryCoverInline: CGFloat = 26
    static let accessoryTitleIdeal: CGFloat = 132
    static let accessoryTitleMin: CGFloat = 60
    static let accessoryLabelMax: CGFloat = 96
    static let dividerHeight: CGFloat = 22
    /// Light disc of the cover badge, the gap around it and the progress ring's stroke.
    static let badgeDisc: CGFloat = 18
    static let badgeGap: CGFloat = 2
    static let badgeRing: CGFloat = 2
    static let lineHeight: CGFloat = 4
    static let lineHeightWide: CGFloat = 5
    static let thumb: CGFloat = 11
    static let thumbWide: CGFloat = 15
    static let loopTick = CGSize(width: 2, height: 12)
    static let scrubTouchHeight: CGFloat = 32
    /// A haptic tick for every this many seconds of scrub travel.
    static let scrubTickSeconds: TimeInterval = 5
    static let skipSeconds: TimeInterval = 10
    static let sheetCoverMax: CGFloat = 280
    static let sheetCoverShare: CGFloat = 0.62
    static let sheetCoverCompact: CGFloat = 132
    static let sheetContentMax: CGFloat = 460
    static let sheetPlay: CGFloat = 64
    static let sheetSkipIcon: CGFloat = 26
}

enum MusicTime {
    /// "1:07" for a position, "-1:07" for time remaining.
    static func text(_ seconds: TimeInterval, remaining: Bool = false) -> String {
        let total = max(0, Int(seconds.rounded(.down)))
        return (remaining ? "-" : "") + String(format: "%d:%02d", total / 60, total % 60)
    }

    static func spoken(_ seconds: TimeInterval) -> String {
        PracticeStats.formatDuration(max(0, Int(seconds.rounded(.down))))
    }
}

/// Feeds the playhead to `content`: every `interval` while music plays, on changes otherwise.
struct MusicClock<Content: View>: View {
    var interval: TimeInterval = 0.25
    @ViewBuilder var content: (TimeInterval) -> Content

    var body: some View {
        let player = MusicPlayer.shared
        let resting = player.position(at: Date())
        TimelineView(.animation(minimumInterval: interval, paused: !player.isPlaying)) { context in
            content(player.isPlaying ? player.position(at: context.date) : resting)
        }
    }
}

/// Play or pause glyph that pops when it flips.
struct MusicPlayGlyph: View {
    let isPlaying: Bool
    var needsConnection = false
    var size: CGFloat = Theme.Size.icon
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            RepsIconView(needsConnection ? .link : isPlaying ? .pause : .play, size: size)
                .id(isPlaying)
                .transition(reduceMotion ? .opacity : .scale(scale: 0.3).combined(with: .opacity))
        }
        .animation(reduceMotion ? Theme.Motion.fade : ToolsMotion.pop, value: isPlaying)
    }
}

/// The scrub line: drag sideways to seek; a drag that heads up or down is left to the page.
struct MusicScrubber: View {
    /// Seconds to draw, already including any draft.
    let position: TimeInterval
    /// The draft position while a finger is down, for the time labels beside the line.
    @Binding var scrub: TimeInterval?
    var isWide = false

    @State private var width: CGFloat = 0
    @State private var origin: TimeInterval?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private typealias M = MusicMetrics

    var body: some View {
        let player = MusicPlayer.shared
        let duration = player.duration
        let line = isWide ? M.lineHeightWide : M.lineHeight
        let thumb = isWide ? M.thumbWide : M.thumb
        let span = max(0, width - thumb)
        let x: (TimeInterval) -> CGFloat = { duration > 0 ? span * min(1, max(0, $0 / duration)) : 0 }
        ZStack(alignment: .leading) {
            Capsule().fill(Theme.track).frame(height: line).padding(.horizontal, thumb / 2)
            if let loop = player.loop, duration > 0 {
                Rectangle().fill(Theme.borderStrong)
                    .frame(width: max(0, x(loop.upperBound) - x(loop.lowerBound)), height: line)
                    .offset(x: thumb / 2 + x(loop.lowerBound))
            }
            Capsule().fill(Theme.inkBright).frame(width: x(position) + thumb / 2, height: line)
            if let loop = player.loop, duration > 0 {
                ForEach([loop.lowerBound, loop.upperBound], id: \.self) { edge in
                    Capsule().fill(Theme.inkBright)
                        .frame(width: M.loopTick.width, height: M.loopTick.height)
                        .offset(x: thumb / 2 + x(edge) - M.loopTick.width / 2)
                }
            }
            Circle().fill(Theme.inkBright)
                .frame(width: thumb, height: thumb)
                .scaleEffect(scrub == nil ? 1 : 1.35)
                .offset(x: x(position))
                .animation(reduceMotion ? nil : Theme.Motion.pressUp, value: scrub == nil)
        }
        .frame(maxWidth: .infinity, minHeight: M.scrubTouchHeight, alignment: .leading)
        .contentShape(Rectangle())
        .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { width = $0 }
        .gesture(HorizontalScrub(isEnabled: duration > 0, onChange: drag, onEnd: lift))
        .simultaneousGesture(SpatialTapGesture().onEnded { tap($0.location.x) })
        .accessibilityElement()
        .accessibilityLabel("Position")
        .accessibilityValue("\(MusicTime.spoken(position)) of \(MusicTime.spoken(duration))")
        .accessibilityAdjustableAction { direction in
            player.skip(by: direction == .increment ? M.skipSeconds : -M.skipSeconds)
        }
    }

    private func drag(_ travel: CGFloat) {
        let player = MusicPlayer.shared
        if origin == nil {
            origin = player.position(at: Date())
            Haptics.shared.select()
        }
        guard let origin, width > 0 else { return }
        let thumb = isWide ? M.thumbWide : M.thumb
        let next = min(player.duration, max(0, origin + Double(travel / max(1, width - thumb)) * player.duration))
        let step = { (seconds: TimeInterval) in Int(seconds / M.scrubTickSeconds) }
        if step(next) != step(scrub ?? origin) { Haptics.shared.stepTick(intensity: 0.45) }
        scrub = next
    }

    /// A tap on the line jumps the playhead there.
    private func tap(_ x: CGFloat) {
        let player = MusicPlayer.shared
        let thumb = isWide ? M.thumbWide : M.thumb
        guard origin == nil, player.duration > 0, width > thumb else { return }
        let share = min(1, max(0, (x - thumb / 2) / (width - thumb)))
        Haptics.shared.tap()
        player.seek(to: Double(share) * player.duration)
    }

    /// Runs on lift and on cancellation, so a touch the system takes away cannot strand a draft.
    private func lift() {
        guard origin != nil else { return }
        origin = nil
        if let scrub { MusicPlayer.shared.seek(to: scrub) }
        scrub = nil
    }
}
