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
        .smartPracticeCorner()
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

    @State private var jumpRequest: Int?
    @State private var readsFromScroll = false
    private typealias M = PracticeMetrics.Focus

    private var staffScale: CGFloat {
        switch layoutClass {
        case .compact: M.staffScaleCompact
        case .regular: M.staffScaleRegular
        case .wide: M.staffScaleWide
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            if song.kind == .text, !song.sections.isEmpty {
                ReadingPhraseHeader(song: song, inFocus: true, select: select) {
                    MetronomeCard(song: song, readingControls: true)
                    closeButton
                }
                .frame(maxWidth: Theme.Layout.maxContentWidth)
                .padding(.horizontal, layoutClass.gutter)
            } else {
                closeButton.frame(maxWidth: .infinity, alignment: .trailing)
            }
            if song.kind == .pdf {
                pdf
            } else {
                ContinuousSongSheet(song: song, readsFromScroll: $readsFromScroll, expanded: true, zoom: staffScale, jumpRequest: $jumpRequest)
                    .frame(maxWidth: Theme.Layout.maxContentWidth)
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if song.kind == .text, !song.sections.isEmpty {
                SectionPlaybackActions(song: song)
                    .frame(maxWidth: 520)
                    .padding(.horizontal, Theme.Spacing.l)
                    .padding(.vertical, Theme.Spacing.s)
            }
        }
    }

    private var closeButton: some View {
        Button(action: close) {
            RepsIconView(song.kind == .pdf ? .close : .shrink)
                .frame(width: Theme.Size.minTouch, height: Theme.Size.minTouch)
                .contentShape(Rectangle())
        }
        .buttonStyle(.repsBare)
        .keyboardShortcut(.cancelAction)
        .accessibilityLabel("Close expanded tab viewer")
    }

    /// A PDF that is on this device opens in `TabDocumentViewer` instead; this is what is left.
    private var pdf: some View {
        Text("This PDF is no longer on this device.")
            .repsText(.callout)
            .foregroundStyle(Theme.muted)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func select(_ target: Int) {
        readsFromScroll = false
        if store.song(id: song.id)?.currentSectionIndex != target {
            store.updateSong(song.id) { $0.lastSection = target }
        }
        jumpRequest = target
    }
}

/// The menu follows the section at the reading edge; the transport can play a different section.
struct ReadingPhraseHeader<Trailing: View>: View {
    let song: Song
    var inFocus = false
    var select: (Int) -> Void
    @ViewBuilder var trailing: Trailing
    @Environment(PracticePlayback.self) private var playback
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let index = song.currentSectionIndex
        let title = song.sections[safe: index]?.name ?? "Section"
        HStack(spacing: 0) {
            Menu {
                ForEach(song.sections.indices, id: \.self) { offset in
                    let playing = playback.soundingSection == offset
                    let name = "\(offset + 1). \(song.sections[offset].name)" + (playing ? " · Playing" : "")
                    Button {
                        select(offset)
                    } label: {
                        if offset == index { Label(name, systemImage: "checkmark") }
                        else { Text(name) }
                    }
                    .accessibilityIdentifier("reading-phrase-\(offset)")
                }
            } label: {
                HStack(spacing: Theme.Spacing.s) {
                    if !typeSize.isAccessibilitySize {
                        Text(String(format: "%02d", index + 1))
                            .repsText(.caption).monospacedDigit()
                            .foregroundStyle(Theme.muted)
                    }
                    Text(title)
                        .repsText(.bodyStrong)
                        .lineLimit(1)
                    Image(systemName: "chevron.down")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(Theme.muted)
                }
                .frame(maxWidth: .infinity, minHeight: Theme.Size.minTouch, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.repsBare)
            .accessibilityLabel("Current phrase")
            .accessibilityValue("\(title), section \(index + 1) of \(song.sections.count)")
            .accessibilityHint("Choose a section to read")
            .accessibilityIdentifier(inFocus ? "focused-reading-phrase-menu" : "reading-phrase-menu")
            trailing
        }
        .foregroundStyle(Theme.inkBright)
        .padding(.leading, Theme.Spacing.m)
        .padding(.trailing, Theme.Spacing.xs)
        .background(Theme.panel, in: RoundedRectangle(cornerRadius: Theme.Radius.control))
        .overlay {
            RoundedRectangle(cornerRadius: Theme.Radius.control)
                .strokeBorder(Theme.border, lineWidth: Theme.Stroke.hairline)
                .allowsHitTesting(false)
        }
    }
}
