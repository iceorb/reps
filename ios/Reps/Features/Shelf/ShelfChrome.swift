import SwiftUI

/// Search field and sort menu (web `.bv-toolbar`). Matte capsules in the compact column;
/// glass when it floats over the stage on wider layouts.
struct ShelfToolbar: View {
    @Binding var query: String
    @Binding var sort: ShelfSort
    var floating: Bool
    var searching: FocusState<Bool>.Binding

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        // At accessibility sizes the two controls stack so neither is squeezed.
        let arrangement = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .trailing, spacing: Theme.Spacing.s))
            : AnyLayout(HStackLayout(spacing: Theme.Spacing.s))
        GlassEffectContainer(spacing: Theme.Spacing.s) {
            arrangement {
                searchField
                sortMenu
            }
        }
    }

    private var searchField: some View {
        HStack(spacing: Theme.Spacing.s) {
            RepsIconView(.search, size: Theme.Size.icon - 1).foregroundStyle(Theme.muted)
            TextField("Search", text: $query, prompt: Text("Search").foregroundStyle(Theme.muted))
                .repsText(.callout)
                .foregroundStyle(Theme.ink)
                .tint(Theme.inkBright)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.search)
                .focused(searching)
                .accessibilityLabel("Search songs, artists, difficulty or playing style")
            if !query.isEmpty {
                Button {
                    query = ""
                } label: {
                    RepsIconView(.close, size: Theme.Size.iconSmall)
                        .foregroundStyle(Theme.muted)
                        .frame(width: Theme.Size.iconButton - 6, height: ShelfMetrics.controlHeight)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.repsBare)
                .accessibilityLabel("Clear search")
                .transition(.scale(scale: 0.6).combined(with: .opacity))
            }
        }
        .padding(.leading, Theme.Spacing.m + 2)
        .padding(.trailing, query.isEmpty ? Theme.Spacing.m + 2 : Theme.Spacing.xs)
        .frame(minHeight: ShelfMetrics.controlHeight)
        .frame(maxWidth: floating ? ShelfMetrics.searchWidth : .infinity)
        .modifier(ShelfControlSurface(floating: floating))
        .contentShape(Capsule())
        .onTapGesture { searching.wrappedValue = true }
        .animation(Theme.Motion.pressUp, value: query.isEmpty)
    }

    private var sortMenu: some View {
        Menu {
            Picker("Sort songs", selection: $sort) {
                ForEach(ShelfSort.allCases) { Text($0.title).tag($0) }
            }
        } label: {
            HStack(spacing: Theme.Spacing.xs) {
                Text(sort.title)
                    .repsText(.callout)
                    .lineLimit(1)
                    .contentTransition(.interpolate)
                RepsIconView(.chevron, size: Theme.Size.icon - 3)
            }
            .foregroundStyle(Theme.ink)
            .padding(.horizontal, Theme.Spacing.m + 2)
            .frame(minHeight: ShelfMetrics.controlHeight)
            .modifier(ShelfControlSurface(floating: floating))
            .contentShape(Capsule())
        }
        .fixedSize(horizontal: true, vertical: false)
        .animation(Theme.Motion.reflow, value: sort)
        .accessibilityLabel("Sort songs")
        .accessibilityValue(sort.title)
    }
}

/// Capsule material for a toolbar control: glass while floating, matte otherwise. One
/// modifier for both so the control keeps its identity (and focus) when the layout changes.
private struct ShelfControlSurface: ViewModifier {
    var floating: Bool

    func body(content: Content) -> some View {
        content
            .background(floating ? Color.clear : Theme.panel, in: Capsule())
            .overlay(Capsule().strokeBorder(floating ? Color.clear : Theme.border, lineWidth: Theme.Stroke.hairline))
            .glassEffect(floating ? .regular.interactive() : .identity, in: Capsule())
    }
}

/// Title and artist of the selected song with its actions (web `.case-detail`).
struct ShelfActionBar: View {
    let song: Song?
    let actionTitle: String
    var managing: Bool
    var onOpen: (Song) -> Void
    var onPin: (Song) -> Void
    var onRemove: (Song) -> Void

    @State private var confirmingRemoval: Song?
    @Environment(\.layoutClass) private var layoutClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .center, spacing: Theme.Spacing.m) {
                caption
                Spacer(minLength: Theme.Spacing.s)
                actions.fixedSize().layoutPriority(1)
            }
            VStack(alignment: .leading, spacing: Theme.Spacing.m) {
                caption
                actions
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(minHeight: Theme.Size.minTouch)
        .readableContent(maxWidth: .infinity)
        .padding(.vertical, Theme.Spacing.m)
        .background(Theme.paper)
        .overlay(alignment: .top) { Theme.border.frame(height: Theme.Stroke.hairline) }
        .animation(reduceMotion ? .easeOut(duration: 0.15) : Theme.Motion.reflow, value: song?.id)
        #if DEBUG
        .task { if ShelfDebug.flag("ConfirmRemove") { confirmingRemoval = song } }
        #endif
    }

    @ViewBuilder
    private var caption: some View {
        if let song {
            VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                Text(song.title)
                    .shelfCaseTitle()
                    .foregroundStyle(Theme.inkBright)
                    .lineLimit(2)
                if let artist = song.artist, !artist.isEmpty {
                    Text(artist).repsText(.callout).foregroundStyle(Theme.muted).lineLimit(1)
                }
                ArrangementRatingView(rating: song.arrangementRating)
            }
            .fixedSize(horizontal: false, vertical: true)
            .id(song.id)
            .transition(reduceMotion ? AnyTransition.opacity : AnyTransition(.blurReplace))
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
        } else {
            Text("Choose a case")
                .repsText(.eyebrow)
                .foregroundStyle(Theme.muted)
                .transition(.opacity)
        }
    }

    @ViewBuilder
    private var actions: some View {
        if let song {
            HStack(spacing: Theme.Spacing.s - 2) {
                Button { onOpen(song) } label: {
                    Text(actionTitle)
                        .lineLimit(1)
                        .fixedSize()
                        .contentTransition(.interpolate)
                }
                .buttonStyle(.repsPrimary)
                if managing {
                    Button { onPin(song) } label: {
                        RepsIconView(.pin)
                            .foregroundStyle(song.isPinned ? Theme.inkBright : Theme.muted)
                            .rotationEffect(.degrees(song.isPinned || reduceMotion ? 0 : -24))
                            .offset(y: song.isPinned || reduceMotion ? 0 : -1.5)
                            .modifier(ShelfSquareControl(isOn: song.isPinned))
                    }
                    .buttonStyle(.reps(.bare, haptic: .toggle))
                    .animation(reduceMotion ? .easeOut(duration: 0.15) : Theme.Motion.pressUp, value: song.isPinned)
                    .accessibilityLabel(song.isPinned ? "Unpin song" : "Pin song")
                    .accessibilityAddTraits(song.isPinned ? .isSelected : [])

                    Button { confirmingRemoval = song } label: {
                        RepsIconView(.trash)
                            .foregroundStyle(Theme.muted)
                            .modifier(ShelfSquareControl(isOn: false))
                    }
                    .buttonStyle(.repsBare)
                    .accessibilityLabel("Remove song")
                    .confirmationDialog("Remove song?", isPresented: removalBinding, titleVisibility: .visible, presenting: confirmingRemoval) { song in
                        Button("Remove song", role: .destructive) { onRemove(song) }
                        Button("Cancel", role: .cancel) {}
                    } message: { song in
                        Text("Remove \(song.title) and its notes from this device? Your practice log will keep its session history.")
                    }
                }
            }
            .transition(.opacity)
        }
    }

    private var removalBinding: Binding<Bool> {
        Binding(get: { confirmingRemoval != nil }, set: { if !$0 { confirmingRemoval = nil } })
    }
}

/// 44pt bordered square behind the pin and remove icons (web `.case-actions .bv-icon-button`).
private struct ShelfSquareControl: ViewModifier {
    var isOn: Bool

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous)
        content
            .frame(width: Theme.Size.minTouch, height: Theme.Size.minTouch)
            .background(isOn ? Theme.panelRaised : Theme.panel, in: shape)
            .overlay(shape.strokeBorder(isOn ? Theme.borderBright : Theme.borderStrong, lineWidth: Theme.Stroke.hairline))
            .contentShape(shape)
    }
}

/// The labelled cover buttons under the stage (web `.case-rail`). Selecting one scrolls the
/// stage to that case; the strip follows the stage's selection the other way.
struct ShelfStrip: View {
    let songs: [Song]
    let selection: Song.ID?
    var onSelect: (Song) -> Void

    @Environment(\.layoutClass) private var layoutClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: Theme.Spacing.xs + 2) {
                    ForEach(songs) { song in
                        ShelfStripButton(song: song, isSelected: song.id == selection) { onSelect(song) }
                            .id(song.id)
                    }
                }
                .padding(.horizontal, layoutClass.gutter - Theme.Spacing.xs - 2)
                .padding(.vertical, Theme.Spacing.s)
            }
            .onChange(of: selection, initial: true) { _, id in
                guard let id else { return }
                withAnimation(reduceMotion ? nil : Theme.Motion.reflow) { proxy.scrollTo(id, anchor: .center) }
            }
        }
        .background(Theme.stage)
        .overlay(alignment: .top) { Theme.border.frame(height: Theme.Stroke.hairline) }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Song cases")
    }
}

private struct ShelfStripButton: View {
    let song: Song
    let isSelected: Bool
    var action: () -> Void

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.cover, style: .continuous)
        Button(action: action) {
            HStack(spacing: Theme.Spacing.s) {
                MiniCaseCover(song: song)
                Text(song.title)
                    .shelfStripTitle()
                    .foregroundStyle(isSelected ? Theme.inkBright : Theme.ink)
                    .lineLimit(1)
                    .frame(maxWidth: ShelfMetrics.stripLabelMax, alignment: .leading)
                    .fixedSize(horizontal: true, vertical: false)
            }
            .padding(Theme.Spacing.xs + 2)
            .padding(.trailing, Theme.Spacing.xs)
            .frame(minHeight: Theme.Size.minTouch)
            .background(isSelected ? Theme.panelRaised : .clear, in: shape)
            .overlay(shape.strokeBorder(isSelected ? Theme.borderBright : .clear, lineWidth: Theme.Stroke.hairline))
            .contentShape(shape)
        }
        .buttonStyle(.reps(.bare, haptic: .select))
        .animation(Theme.Motion.pressUp, value: isSelected)
        .accessibilityLabel("Select \(song.title)\(song.artist.map { " by \($0)" } ?? "")")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// A thumbnail jewel case: the recording's cover (or the brand label) as the disc, behind a
/// hub and a hinge edge (web `.case-cover`).
struct MiniCaseCover: View {
    let song: Song

    var body: some View {
        let size = ShelfMetrics.stripCover
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.small / 2, style: .continuous)
        ZStack {
            shape.fill(Theme.track)
            Group {
                if let artwork = song.artwork {
                    Image(artwork.assetName).resizable().scaledToFill()
                } else {
                    Canvas { context, canvas in
                        var label = context
                        // Zoomed in so the waves still read at thumbnail size.
                        let scale = max(canvas.width, canvas.height) / (CaseRenderer.labelSide * 0.36)
                        label.scaleBy(x: scale, y: scale)
                        CaseRenderer.drawLabel(label, title: nil)
                    }
                }
            }
            .frame(width: size.width * 0.86, height: size.height * 0.92)
            .clipShape(Ellipse())
            Circle()
                .fill(Theme.track)
                .overlay(Circle().strokeBorder(Theme.borderBright, lineWidth: Theme.Stroke.hairline))
                .frame(width: size.width * 0.16)
        }
        .frame(width: size.width, height: size.height)
        .overlay(shape.strokeBorder(Theme.borderStrong, lineWidth: Theme.Stroke.hairline))
        .overlay(alignment: .leading) {
            Theme.borderStrong.frame(width: 3).clipShape(shape)
        }
        .accessibilityHidden(true)
    }
}

/// Shown in place of the stage when there is nothing to put on it (web `.bv-empty`).
struct ShelfEmptyState: View {
    let icon: RepsIcon
    let title: String
    let message: String
    var actionTitle: String?
    var action: (() -> Void)?

    var body: some View {
        VStack(spacing: Theme.Spacing.s) {
            RepsIconView(icon)
                .foregroundStyle(Theme.inkBright)
                .frame(width: Theme.Size.minTouch, height: Theme.Size.minTouch)
                .background(Theme.panelRaised, in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
                .padding(.bottom, Theme.Spacing.xs)
            Text(title).repsText(.title).foregroundStyle(Theme.inkBright)
            Text(message)
                .repsText(.callout)
                .foregroundStyle(Theme.muted)
                .multilineTextAlignment(.center)
            if let actionTitle, let action {
                Button(actionTitle, action: action)
                    .buttonStyle(.repsPlain)
                    .padding(.top, Theme.Spacing.s)
            }
        }
        .padding(.horizontal, Theme.Spacing.xxl)
        .padding(.vertical, Theme.Spacing.xxxl)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .contain)
    }
}
