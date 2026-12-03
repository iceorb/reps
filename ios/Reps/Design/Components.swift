import SwiftUI

/// Matte panel with a hairline border (web `.card`). Not glass.
struct Card<Content: View>: View {
    var padding: EdgeInsets = Theme.Spacing.cardPadding
    var fill: Color = Theme.panel
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.m) { content }
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(fill, in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
                .strokeBorder(Theme.border, lineWidth: Theme.Stroke.hairline))
    }
}

/// Icon + condensed title + trailing accessory (web `.card-header`).
struct SectionHeader<Trailing: View>: View {
    let title: String
    var icon: RepsIcon?
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(spacing: Theme.Spacing.s) {
            HStack(spacing: Theme.Spacing.s + 2) {
                if let icon { RepsIconView(icon).foregroundStyle(Theme.inkBright) }
                Text(title).repsText(.title).foregroundStyle(Theme.inkBright)
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            Spacer(minLength: Theme.Spacing.s)
            trailing
        }
        .frame(minHeight: Theme.Size.iconButton)
    }
}

extension SectionHeader where Trailing == EmptyView {
    init(title: String, icon: RepsIcon? = nil) {
        self.init(title: title, icon: icon) { EmptyView() }
    }
}

/// Small rounded label. With an action it becomes a selectable chip (section list, filters);
/// without one it is static metadata (song chips).
struct Chip: View {
    let title: String
    var icon: RepsIcon?
    var isSelected = false
    var action: (() -> Void)?

    var body: some View {
        if let action {
            Button(action: action) { label }
                .buttonStyle(.reps(.bare, haptic: .select))
                .accessibilityAddTraits(isSelected ? .isSelected : [])
        } else {
            label
        }
    }

    private var label: some View {
        HStack(spacing: Theme.Spacing.xs + 2) {
            if let icon { RepsIconView(icon, size: Theme.Size.iconSmall).foregroundStyle(Theme.muted) }
            Text(title).repsText(.callout)
        }
        .foregroundStyle(isSelected ? Theme.inkBright : (action == nil ? Theme.ink : Theme.muted))
        .padding(.horizontal, Theme.Spacing.m - 2)
        .padding(.vertical, Theme.Spacing.xs + 1)
        .frame(minHeight: action == nil ? 0 : 30)
        .background(isSelected ? Theme.track : (action == nil ? Theme.panelRaised : .clear),
                    in: RoundedRectangle(cornerRadius: Theme.Radius.chip, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Theme.Radius.chip, style: .continuous)
            .strokeBorder(isSelected ? Theme.borderStrong : (action == nil ? Theme.border : .clear), lineWidth: Theme.Stroke.hairline))
    }
}

/// Thin rounded progress bar (goal track, ranking bars).
struct ProgressTrack: View {
    /// 0...1
    var value: Double
    var height: CGFloat = Theme.Size.track
    var fill: Color = Theme.inkBright
    var track: Color = Theme.track

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(track)
                Capsule().fill(fill).frame(width: proxy.size.width * min(1, max(0, value)))
            }
        }
        .frame(height: height)
        .animation(.spring(duration: 0.4), value: value)
        .accessibilityElement()
        .accessibilityValue(Text(value, format: .percent.precision(.fractionLength(0))))
    }
}

/// The web's page header: date eyebrow, condensed title, then trailing controls (goal, primary action).
struct PageHeader<Trailing: View>: View {
    let title: String
    var date = Date()
    @ViewBuilder var trailing: Trailing
    @Environment(\.layoutClass) private var layoutClass
    @Environment(\.windowControlsInset) private var windowControls

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .center, spacing: Theme.Spacing.l) {
                titleBlock
                Spacer(minLength: Theme.Spacing.s)
                HStack(spacing: Theme.Spacing.l) { trailing }
            }
            VStack(alignment: .leading, spacing: Theme.Spacing.m) {
                titleBlock
                HStack(spacing: Theme.Spacing.m) { trailing }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            // Large type: the controls take a line each rather than wrap their labels.
            VStack(alignment: .leading, spacing: Theme.Spacing.m) {
                titleBlock
                FlowLayout(spacing: Theme.Spacing.m) { trailing }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.top, Theme.Spacing.m)
    }

    private var titleBlock: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            Text(date, format: .dateTime.weekday(.wide).month(.wide).day())
                .repsText(.eyebrow)
                .foregroundStyle(Theme.muted)
                // In an iPad window the system's window controls sit in the top-leading corner.
                .padding(.leading, max(0, windowControls.width - layoutClass.gutter))
            Text(title)
                .repsText(.pageTitle)
                .foregroundStyle(Theme.inkBright)
                .accessibilityAddTraits(.isHeader)
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// Song artwork from the asset catalog, or a quiet placeholder for uploaded tabs.
struct CoverArt: View {
    let song: Song?
    var size: CGFloat = Theme.Size.coverThumb
    var radius: CGFloat = Theme.Radius.cover

    var body: some View {
        Group {
            if let artwork = song?.artwork {
                Image(artwork.assetName).resizable().scaledToFill()
            } else {
                ZStack {
                    Theme.track
                    RepsIconView(.music, size: size * 0.4).foregroundStyle(Theme.muted)
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(Theme.border, lineWidth: Theme.Stroke.hairline))
        .accessibilityHidden(true)
    }
}

/// MM:SS that rolls digit by digit as it changes.
struct RollingClockText: View {
    let seconds: Int
    var style: RepsTextStyle = .numeralLarge
    var countsDown = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Text(PracticeStats.clockText(seconds))
            .repsText(style)
            .contentTransition(reduceMotion ? .identity : .numericText(countsDown: countsDown))
            .animation(reduceMotion ? nil : .snappy(duration: 0.3), value: seconds)
            .accessibilityLabel(PracticeStats.formatDuration(seconds))
    }
}

/// Brief status message pinned above the tab bar (web `#toast`).
struct Toast: ViewModifier {
    @Binding var message: String?

    func body(content: Content) -> some View {
        content.overlay(alignment: .bottom) {
            if let message {
                Text(message)
                    .repsText(.callout)
                    .foregroundStyle(Theme.ink)
                    .padding(.horizontal, Theme.Spacing.l)
                    .padding(.vertical, Theme.Spacing.m - 1)
                    .glassEffect(.regular, in: Capsule())
                    .padding(.bottom, Theme.Spacing.l)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .task(id: message) {
                        try? await Task.sleep(for: .seconds(3.4))
                        withAnimation { self.message = nil }
                    }
                    .accessibilityAddTraits(.updatesFrequently)
            }
        }
        .animation(.spring(duration: 0.3), value: message)
    }
}

extension View {
    func toast(_ message: Binding<String?>) -> some View { modifier(Toast(message: message)) }
}

/// A message with one action, shown where the foundation toast sits.
struct ActionToast: Identifiable {
    let id = UUID()
    var message: String
    var actionTitle: String
    var action: () -> Void
}

private struct ActionToastModifier: ViewModifier {
    @Binding var toast: ActionToast?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content.overlay(alignment: .bottom) {
            if let toast {
                HStack(spacing: Theme.Spacing.m) {
                    Text(toast.message).repsText(.callout).foregroundStyle(Theme.ink)
                    Button(toast.actionTitle) {
                        toast.action()
                        self.toast = nil
                    }
                    .buttonStyle(.repsBare)
                    .repsText(.bodyStrong)
                    .foregroundStyle(Theme.inkBright)
                    .frame(minHeight: Theme.Size.minTouch)
                    .padding(.horizontal, Theme.Spacing.xs)
                }
                .padding(.leading, Theme.Spacing.l)
                .padding(.trailing, Theme.Spacing.m)
                .glassEffect(.regular.interactive(), in: Capsule())
                .padding(.bottom, Theme.Spacing.l)
                .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
                .id(toast.id)
                .task(id: toast.id) {
                    try? await Task.sleep(for: Theme.Motion.toastLifetime)
                    if self.toast?.id == toast.id { self.toast = nil }
                }
                .accessibilityElement(children: .contain)
            }
        }
        .animation(reduceMotion ? Theme.Motion.fade : Theme.Motion.reflow, value: toast?.id)
    }
}

extension View {
    func actionToast(_ toast: Binding<ActionToast?>) -> some View { modifier(ActionToastModifier(toast: toast)) }
}
