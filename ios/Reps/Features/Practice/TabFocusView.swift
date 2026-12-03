import SwiftUI

/// Focus mode: the tab full screen at a larger size, with a small floating glass bar.
/// Keeps the screen awake while it is open.
struct TabFocusView: View {
    let songID: String
    @Environment(LibraryStore.self) private var store
    @Environment(PracticePlayback.self) private var playback
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        Group {
            if let song = store.song(id: songID) {
                FocusContent(song: song, close: { dismiss() })
            } else {
                Theme.tabPaper.onAppear { dismiss() }
            }
        }
        .measuresLayoutClass()
        .background(Theme.tabPaper.ignoresSafeArea())
        .onAppear { playback.isFocused = true }
        .onDisappear { playback.isFocused = false }
    }
}

private struct FocusContent: View {
    let song: Song
    var close: () -> Void
    @Environment(LibraryStore.self) private var store
    @Environment(PracticePlayback.self) private var playback
    @Environment(\.layoutClass) private var layoutClass
    @Environment(\.windowControlsInset) private var windowControls
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var slidesForward = true

    private typealias M = PracticeMetrics.Focus

    private var staffScale: CGFloat {
        switch layoutClass {
        case .compact: M.staffScaleCompact
        case .regular: M.staffScaleRegular
        case .wide: M.staffScaleWide
        }
    }

    var body: some View {
        let index = song.currentSectionIndex
        Group {
            if song.kind == .pdf {
                pdf
            } else {
                ScoreScroller {
                    VStack(alignment: .leading, spacing: Theme.Spacing.xl) {
                        heading(index: index)
                        SectionNotation(song: song, score: playback.tabScore(for: song), style: .body, zoom: staffScale)
                    }
                    .transition(SectionSlide.transition(forward: slidesForward, reduceMotion: reduceMotion))
                    .id(index)
                    .readableContent()
                    .padding(.vertical, Theme.Spacing.xl)
                }
                .scrollIndicators(.hidden)
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            FocusBar(song: song, step: step, close: close)
                .padding(.horizontal, Theme.Spacing.l)
                .padding(.vertical, Theme.Spacing.s)
        }
    }

    private func heading(index: Int) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            Text(song.title)
                .repsText(.eyebrow)
                .foregroundStyle(Theme.muted)
                .lineLimit(1)
                // In an iPad window the system's window controls sit in the top-leading corner.
                .padding(.leading, max(0, windowControls.width - layoutClass.gutter))
            Text(song.sections[safe: index]?.name ?? "Tab")
                .repsText(.pageTitle)
                .foregroundStyle(Theme.inkBright)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
        }
    }

    /// A PDF that is on this device opens in `TabDocumentViewer` instead; this is what is left.
    private var pdf: some View {
        Text("This PDF is no longer on this device.")
            .repsText(.callout)
            .foregroundStyle(Theme.muted)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func step(_ delta: Int) {
        let current = song.currentSectionIndex
        let target = current + delta
        guard song.sections.indices.contains(target) else { return }
        slidesForward = delta > 0
        DispatchQueue.main.async {
            withAnimation(reduceMotion ? .easeInOut(duration: 0.2) : Theme.Motion.reflow) {
                _ = store.updateSong(song.id) { $0.lastSection = target }
            }
        }
    }
}

/// The floating bar: play/stop when the section can be played, the section stepper, close.
/// Glass because it rides above the tab.
private struct FocusBar: View {
    let song: Song
    var step: (Int) -> Void
    var close: () -> Void
    @Environment(PracticePlayback.self) private var playback

    private typealias M = PracticeMetrics.Focus

    var body: some View {
        GlassEffectContainer(spacing: M.barGap) {
            HStack(spacing: M.barGap) {
                if song.kind == .text, playback.canPlay {
                    PlayButton(showsLabel: false, discSize: M.barHeight - Theme.Spacing.m, iconSize: M.playIcon)
                        .frame(width: M.barHeight, height: M.barHeight)
                        .glassEffect(.regular, in: Circle())
                }
                if song.sections.count > 1 {
                    SectionStepper(index: song.currentSectionIndex, count: song.sections.count, step: step)
                        .padding(.horizontal, Theme.Spacing.s)
                        .frame(height: M.barHeight)
                        .glassEffect(.regular, in: Capsule())
                }
                Spacer(minLength: 0)
                Button(action: close) {
                    RepsIconView(song.kind == .pdf ? .close : .shrink)
                        .foregroundStyle(Theme.inkBright)
                        .frame(width: M.barHeight, height: M.barHeight)
                        .contentShape(Circle())
                }
                .buttonStyle(.repsBare)
                .glassEffect(.regular, in: Circle())
                .keyboardShortcut(.cancelAction)
                .accessibilityLabel("Close expanded tab viewer")
            }
        }
    }
}

/// Previous / next section with a rolling "01 / 02".
private struct SectionStepper: View {
    let index: Int
    let count: Int
    var step: (Int) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 0) {
            arrow(-1, label: "Previous section", enabled: index > 0)
            Text(String(format: "%02d / %02d", index + 1, max(1, count)))
                .repsText(.label)
                .monospacedDigit()
                .foregroundStyle(Theme.ink)
                .contentTransition(reduceMotion ? .identity : .numericText(value: Double(index)))
                .animation(reduceMotion ? nil : .snappy(duration: 0.3), value: index)
                .fixedSize()
            arrow(1, label: "Next section", enabled: index < count - 1)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Section")
        .accessibilityValue("\(index + 1) of \(max(1, count))")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: step(1)
            case .decrement: step(-1)
            @unknown default: break
            }
        }
    }

    private func arrow(_ delta: Int, label: String, enabled: Bool) -> some View {
        Button { step(delta) } label: {
            RepsIconView(.chevron)
                .rotationEffect(.degrees(delta < 0 ? 90 : -90))
                .foregroundStyle(Theme.inkBright)
                .frame(width: Theme.Size.minTouch - Theme.Spacing.s, height: Theme.Size.minTouch)
                .contentShape(Rectangle())
        }
        .buttonStyle(.reps(.bare, haptic: .select))
        .disabled(!enabled)
        .accessibilityLabel(label)
    }
}
