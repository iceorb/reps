import SwiftUI

/// Song library (web `#library`): header and the tall shelf, then a place to drop or paste a
/// new tab. A file, picture or text dropped anywhere on the screen opens the importer with it;
/// every arrival is read by `Ingest`.
struct LibraryScreen: View {
    @Environment(LibraryStore.self) private var store
    @Environment(AppRouter.self) private var router
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var selection: Song.ID?
    @State private var importing: ImportRequest?
    @State private var editingGoal = false
    @State private var dropTargeted = false
    @State private var message: String?

    var body: some View {
        ScreenScroll {
            PageHeader(title: AppTab.library.pageTitle) {
                GoalButton { editingGoal = true }
                Button { importing = ImportRequest() } label: {
                    Label { Text("Upload tab") } icon: { RepsIconView(.upload, size: 17) }
                }
                .buttonStyle(.repsPrimary)
            }
            .readableContent()
        } shelf: {
            ShelfView(songs: store.songs, selection: $selection, stageHeight: Theme.Size.shelfStageTall) {
                router.practice(songID: $0.id)
            }
            .onImport { importing = ImportRequest() }
        } content: {
            AddTabCard(isTargeted: dropTargeted,
                       onChoose: { importing = ImportRequest() },
                       onPaste: { receive($0) })
        }
        .onDrop(of: Ingest.dropTypes, isTargeted: $dropTargeted) { providers in
            TabImport.draft(from: providers) { receive($0) }
            return true
        }
        .animation(Theme.Motion.reduced(Theme.Motion.reflow, reduce: reduceMotion), value: dropTargeted)
        .onChange(of: dropTargeted) { _, targeted in if targeted { Haptics.shared.select() } }
        .sheet(item: $importing) { ImportSheet(draft: $0.draft) }
        .sheet(isPresented: $editingGoal) { DailyGoalSheet() }
        .toast($message)
        .onAppear {
            claimRequestedCase()
            #if DEBUG
            switch DebugLaunch.string("RepsLibrarySheet") {
            case "drop": dropTargeted = true
            case .some where importing == nil: importing = ImportRequest()
            default: break
            }
            #endif
        }
        .onChange(of: router.requestedShelfSongID) { claimRequestedCase() }
    }

    private func receive(_ result: Result<ImportDraft, TabImportError>) {
        switch result {
        case .success(let draft):
            Haptics.shared.tap()
            importing = ImportRequest(draft: draft)
        case .failure(let problem):
            Haptics.shared.error()
            message = problem.errorDescription
        }
    }

    private func claimRequestedCase() {
        if let requested = router.requestedShelfSongID {
            selection = requested
            router.requestedShelfSongID = nil
        } else if selection == nil {
            selection = router.selectedSongID
        }
    }
}

/// Drop target and clipboard paste for a new tab; lights up while a drag is over the screen.
private struct AddTabCard: View {
    let isTargeted: Bool
    var onChoose: () -> Void
    var onPaste: (Result<ImportDraft, TabImportError>) -> Void
    @Environment(\.layoutClass) private var layoutClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let liftScale: CGFloat = 1.015

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
        ViewThatFits(in: .horizontal) {
            HStack(spacing: Theme.Spacing.l) {
                mark
                copy
                Spacer(minLength: Theme.Spacing.s)
                actions
            }
            VStack(alignment: .leading, spacing: Theme.Spacing.m) {
                HStack(spacing: Theme.Spacing.m) {
                    mark
                    copy
                }
                actions
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(Theme.Spacing.cardPadding)
        .background(isTargeted ? Theme.panelRaised : Theme.panel, in: shape)
        .overlay(DashedOutline(isActive: isTargeted))
        .scaleEffect(isTargeted && !reduceMotion ? Self.liftScale : 1)
        .accessibilityElement(children: .contain)
    }

    private var mark: some View {
        RepsIconView(.upload, size: Theme.Size.icon + 2)
            .foregroundStyle(Theme.inkBright)
            .frame(width: Theme.Size.minTouch, height: Theme.Size.minTouch)
            .background(isTargeted ? Theme.track : Theme.panelRaised, in: Circle())
    }

    private var copy: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
            Text(isTargeted ? "Drop to import" : "Add a tab")
                .repsText(.title)
                .foregroundStyle(Theme.inkBright)
                .contentTransition(.opacity)
            Text(layoutClass.isCompact ? "Paste a tab, or bring in a PDF, photo or text file."
                 : "Drag a PDF, picture or text file here, or text from a page beside Reps. You can paste it too.")
                .repsText(.callout)
                .foregroundStyle(Theme.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var actions: some View {
        HStack(spacing: Theme.Spacing.s) {
            PasteButton(supportedContentTypes: Ingest.dropTypes) { providers in
                TabImport.draft(from: providers) { onPaste($0) }
            }
            .labelStyle(.titleAndIcon)
            .buttonBorderShape(.capsule)
            .tint(Theme.track)
            Button("Add tab", action: onChoose).buttonStyle(.repsPlain)
        }
    }
}
