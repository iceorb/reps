import SwiftUI

enum ShelfSort: String, CaseIterable, Identifiable {
    case library, title, pins
    var id: String { rawValue }
    var title: String {
        switch self {
        case .library: "Library order"
        case .title: "Title A–Z"
        case .pins: "Pinned first"
        }
    }

    func apply(_ songs: [Song]) -> [Song] {
        switch self {
        case .library: songs
        case .title: songs.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        case .pins: songs.enumerated().sorted { ($0.element.isPinned ? 0 : 1, $0.offset) < ($1.element.isPinned ? 0 : 1, $1.offset) }.map(\.element)
        }
    }

    func matching(_ catalog: [Song], query: String) -> [Song] {
        let phrase = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !phrase.isEmpty else { return apply(catalog) }
        let named = catalog.filter {
            [$0.title, $0.artist ?? "", $0.arrangementRating.summary].joined(separator: " ").localizedStandardContains(phrase)
        }
        // Words read from a scan or PDF also find it, after the songs whose name matches.
        let namedIDs = Set(named.map(\.id))
        let read = catalog.filter { song in
            !namedIDs.contains(song.id) && song.recognizedText?.localizedStandardContains(phrase) == true
        }
        return apply(named) + apply(read)
    }
}

/// The Library's song shelf (web `BrowseViews.library`): the
/// CD-case stage, the selected song's action bar, and search + sort.
/// Search and sort sit under the cases in one column and float over the stage on wider layouts.
struct ShelfView: View {
    let songs: [Song]
    @Binding var selection: Song.ID?
    var actionTitle: String
    var stageHeight: CGFloat
    var managing: Bool?
    var onOpen: (Song) -> Void
    private var onImport: (() -> Void)?

    @State private var query = ""
    @State private var sort = ShelfSort.library
    @State private var stage = ShelfStageModel()
    @State private var heights = StageHeightMemo()
    @FocusState private var searching: Bool
    @Environment(\.layoutClass) private var layoutClass
    @Environment(\.isPresented) private var isPresented
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(LibraryStore.self) private var store: LibraryStore?

    /// `managing` shows pin and remove; left nil they appear everywhere except inside a sheet,
    /// where the shelf is only a picker (web `sessionForm`).
    init(songs: [Song], selection: Binding<Song.ID?>, actionTitle: String = "Practice",
         stageHeight: CGFloat = Theme.Size.shelfStage, managing: Bool? = nil, onOpen: @escaping (Song) -> Void) {
        self.songs = songs
        _selection = selection
        self.actionTitle = actionTitle
        self.stageHeight = stageHeight
        self.managing = managing
        self.onOpen = onOpen
    }

    /// Adds an "Import tab" action to the empty-library state.
    func onImport(_ action: @escaping () -> Void) -> ShelfView {
        var copy = self
        copy.onImport = action
        return copy
    }

    private var catalog: [Song] {
        #if DEBUG
        return songs + ShelfView.debugExtras
        #else
        return songs
        #endif
    }

    private var matching: [Song] { sort.matching(catalog, query: query) }

    var body: some View {
        let row = matching
        let selected = row.first { $0.id == selection }
        let arrangement = layoutClass.isCompact
            ? AnyLayout(VStackLayout(spacing: 0)) : AnyLayout(ZStackLayout(alignment: .topTrailing))
        arrangement {
            VStack(spacing: 0) {
                if row.isEmpty {
                    emptyState
                } else {
                    ShelfStage(model: stage, songs: row, selection: selected?.id, actionTitle: actionTitle,
                               topInset: layoutClass.isCompact ? 0 : ShelfMetrics.controlHeight + Theme.Spacing.m * 2)
                        .containerRelativeFrame(.vertical) { viewport, _ in
                            heights.height(viewport: viewport, nominal: stageHeight,
                                           compact: layoutClass.isCompact, frozen: searching)
                        }
                    ShelfActionBar(song: selected, actionTitle: actionTitle, managing: managing ?? !isPresented,
                                   onOpen: { stage.open($0.id) },
                                   onPin: { store?.togglePin($0.id) },
                                   onRemove: remove)
                }
            }
            ShelfToolbar(query: $query, sort: $sort, floating: !layoutClass.isCompact, searching: $searching)
                .padding(.horizontal, layoutClass.gutter)
                .padding(.vertical, Theme.Spacing.m)
        }
        .background(Theme.stage)
        .onChange(of: songs, initial: true) { connect() }
        .onChange(of: row.map(\.id), initial: true) { _, ids in
            if !ids.contains(where: { $0 == selection }) {
                selection = ids.isEmpty ? nil : ids[min(stage.focusIndex, ids.count - 1)]
            }
        }
        .onChange(of: sort) { Haptics.shared.select() }
        #if DEBUG
        .task {
            if let text = ShelfDebug.string("Query") { query = text }
            if let name = ShelfDebug.string("Sort"), let forced = ShelfSort(rawValue: name) { sort = forced }
            if let index = ShelfDebug.int("Select"), catalog.indices.contains(index) { selection = catalog[index].id }
        }
        #endif
    }

    @ViewBuilder
    private var emptyState: some View {
        Group {
            if catalog.isEmpty {
                ShelfEmptyState(icon: .library, title: "Your song library is empty", message: "Import a tab to add a case.",
                                actionTitle: onImport == nil ? nil : "Import tab", action: onImport)
            } else {
                ShelfEmptyState(icon: .search, title: "No matching songs", message: "Try a title, artist, difficulty or playing style.",
                                actionTitle: "Clear search") {
                    query = ""
                    searching = true
                }
            }
        }
        .frame(minHeight: ShelfMetrics.minStage + Theme.Size.minTouch)
        .transition(.opacity)
    }

    /// The stage reports case selections; the binding stays the source of truth.
    private func connect() {
        let binding = $selection
        let current = catalog
        let open = onOpen
        stage.onSelect = { id in binding.wrappedValue = id }
        stage.onOpen = { id in
            guard let song = current.first(where: { $0.id == id }) else { return }
            open(song)
        }
    }

    private func remove(_ song: Song) {
        let row = matching
        let index = row.firstIndex { $0.id == song.id }
        let neighbour = index.flatMap { row.indices.contains($0 + 1) ? row[$0 + 1] : ($0 > 0 ? row[$0 - 1] : nil) }
        Haptics.shared.warning()
        if selection == song.id { selection = neighbour?.id }
        store?.deleteSong(id: song.id)
    }

    #if DEBUG
    /// `-ShelfDebugExtraSongs 50` pads the row with placeholder songs for layout and load checks.
    private static let debugExtras: [Song] = (0..<(ShelfDebug.int("ExtraSongs") ?? 0)).map { index in
        let names = ["Blackbird", "Wonderwall", "Dust in the Wind", "Tears in Heaven", "Fast Car", "Landslide",
                     "Classical Gas", "The Sound of Silence", "Here Comes the Sun", "Romanza"]
        return Song(id: "debug-\(index)", title: "\(names[index % names.count]) \(index / names.count + 1)",
                    artist: "Placeholder", sections: [], libraryOrder: Double(1000 + index))
    }
    #endif
}

/// Remembers the last stage height so it holds still while a keyboard is up: the viewport
/// shrinks under any keyboard (search, practice notes), and a stage that resized with it would
/// shove the page about on every keystroke. Read at layout time, so it cannot lag a frame.
private final class StageHeightMemo {
    private var last: CGFloat?
    private var keyboardUp = false
    private var observers: [NSObjectProtocol] = []

    init() {
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: UIResponder.keyboardWillShowNotification, object: nil, queue: .main) { [weak self] _ in
            self?.keyboardUp = true
        })
        observers.append(center.addObserver(forName: UIResponder.keyboardDidHideNotification, object: nil, queue: .main) { [weak self] _ in
            self?.keyboardUp = false
        })
    }

    deinit { observers.forEach(NotificationCenter.default.removeObserver) }

    func height(viewport: CGFloat, nominal: CGFloat, compact: Bool, frozen: Bool) -> CGFloat {
        if frozen || keyboardUp, let last { return last }
        let height = ShelfMetrics.stageHeight(viewport: viewport, nominal: nominal, compact: compact)
        last = height
        return height
    }
}
