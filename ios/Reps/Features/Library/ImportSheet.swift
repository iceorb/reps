import PDFKit
import SwiftUI
import UniformTypeIdentifiers

/// Bring a tab in and name it (web `import-dialog.js`). The ingest sources pick it: a scan,
/// photos, a file or the clipboard; a drop anywhere on the sheet works too. What was found is
/// shown as it is, and nothing is saved until Import.
struct ImportSheet: View {
    /// A tab that arrived by drop, paste or "Open in" before the sheet opened.
    var initial: ImportDraft?

    @Environment(LibraryStore.self) private var store
    @Environment(AppRouter.self) private var router
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// A file, scan or pictures in hand. Pasted or typed text lives in `pasted` instead, where it can be edited.
    @State private var file: TabImportSource?
    @State private var typing = false
    @State private var pasted = ""
    @State private var title = ""
    @State private var artist = ""
    /// The last title and artist this sheet filled in, so a new arrival may replace them (web `generatedTitle`).
    @State private var generatedTitle = ""
    @State private var generatedArtist = ""
    @State private var pageCount: Int?
    @State private var recognizedText: String?
    @State private var hints: [IngestHints.Suggestion] = []
    /// Ids of the hints that will change the new song: all of them unless the user turns one off.
    @State private var accepted: Set<String> = []
    @State private var error: String?
    @State private var dropTargeted = false
    @State private var pasteFocused = false
    @FocusState private var focus: Field?

    private enum Field { case title, artist }

    private static let pasteHeight: CGFloat = 150
    private static let previewHeight: CGFloat = 220
    private static let previewLines = 400
    private static let thumbnailHeight: CGFloat = 120

    init(draft: ImportDraft? = nil) {
        initial = draft
    }

    var body: some View {
        SheetScaffold(title: "Import tab", detents: [.large]) {
            IngestSourcesView { receive(.success(ImportDraft($0))) }
            chosen
            if hasTab {
                fields.transition(.opacity)
                hintChips
                preview
            }
        } footer: {
            VStack(spacing: Theme.Spacing.s) {
                FormError(message: error)
                HStack(spacing: Theme.Spacing.m) {
                    Button("Cancel") { dismiss() }.buttonStyle(.repsPlain)
                    Button { submit() } label: {
                        Label { Text("Import tab") } icon: { RepsIconView(.upload, size: 17) }
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.reps(.primary, haptic: .none))
                    .disabled(!hasTab)
                }
            }
            .animation(Theme.Motion.fade, value: error)
        }
        .overlay { if dropTargeted { dropHighlight } }
        .onDrop(of: Ingest.dropTypes, isTargeted: $dropTargeted) { providers in
            TabImport.draft(from: providers) { receive($0) }
            return true
        }
        .animation(Theme.Motion.reduced(Theme.Motion.reflow, reduce: reduceMotion), value: hasTab)
        .animation(Theme.Motion.reduced(Theme.Motion.reflow, reduce: reduceMotion), value: hints)
        .animation(Theme.Motion.fade, value: dropTargeted)
        .onChange(of: pasted) {
            clearError()
            if typing { offer(IngestHints(text: pasted).suggestions) }
        }
        .onChange(of: title) { clearError() }
        .onAppear {
            if let initial { receive(.success(initial), haptic: false) }
            #if DEBUG
            if initial == nil, let demo = DebugLaunch.string("RepsLibrarySheet"), demo != "empty" {
                Task { receive(await DebugLaunch.demoImport(demo), haptic: false) }
            }
            #endif
        }
    }

    // MARK: What is in hand

    private var hasTab: Bool { typing || file != nil }

    /// Under the sources: the chosen file, the editable pasted text, or a way to type one in.
    @ViewBuilder
    private var chosen: some View {
        if typing {
            VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                FieldLabel(title: "Tab text")
                pasteEditor
            }
            .transition(.opacity)
        } else if let file {
            chosenFile(file).transition(.opacity)
        } else {
            Button("Type or paste the tab as text instead") {
                typing = true
                pasteFocused = true
            }
            .buttonStyle(.reps(.bare, haptic: .select))
            .repsText(.callout)
            .foregroundStyle(Theme.muted)
            .frame(maxWidth: .infinity, minHeight: Theme.Size.minTouch)
            .contentShape(Rectangle())
        }
    }

    private func chosenFile(_ source: TabImportSource) -> some View {
        HStack(spacing: Theme.Spacing.m) {
            RepsIconView(.file, size: Theme.Size.icon + 2).foregroundStyle(Theme.inkBright)
            Text(source.fileName ?? "Scanned pages").repsText(.bodyStrong).foregroundStyle(Theme.ink).lineLimit(2)
            Spacer(minLength: 0)
        }
        .padding(Theme.Spacing.m)
        .background(Theme.body, in: RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous)
            .strokeBorder(Theme.border, lineWidth: Theme.Stroke.hairline))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Chosen tab, \(source.fileName ?? "scanned pages")")
    }

    private var pasteEditor: some View {
        TabTextEditor(text: $pasted, isFocused: $pasteFocused)
            .padding(.horizontal, Theme.Spacing.s)
            .padding(.vertical, Theme.Spacing.xs)
            .frame(height: Self.pasteHeight)
            .overlay(alignment: .topLeading) {
                if pasted.isEmpty {
                    Text("Paste your guitar tab here")
                        .repsText(.callout)
                        .foregroundStyle(Theme.muted)
                        .padding(.horizontal, Theme.Spacing.m + 1)
                        .padding(.vertical, Theme.Spacing.m)
                        .allowsHitTesting(false)
                }
            }
            .fieldChrome(focused: pasteFocused, minHeight: Self.pasteHeight)
            .accessibilityLabel("Tab text")
    }

    private var fields: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                FieldLabel(title: "Song title")
                TextField("Song title", text: $title)
                    .focused($focus, equals: .title)
                    .submitLabel(.next)
                    .onSubmit { focus = .artist }
                    .fieldChrome(focused: focus == .title)
                    .onChange(of: title) { _, value in
                        if value.count > TabImport.titleLimit { title = String(value.prefix(TabImport.titleLimit)) }
                    }
            }
            VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                FieldLabel(title: "Artist", note: "Optional")
                TextField("Artist name", text: $artist)
                    .focused($focus, equals: .artist)
                    .submitLabel(.done)
                    .fieldChrome(focused: focus == .artist)
                    .accessibilityLabel("Artist, optional")
                    .onChange(of: artist) { _, value in
                        if value.count > TabImport.titleLimit { artist = String(value.prefix(TabImport.titleLimit)) }
                    }
            }
        }
    }

    // MARK: Hints

    /// Capo, tuning and tempo read from the tab. They apply unless a chip is tapped off.
    @ViewBuilder
    private var hintChips: some View {
        if !hints.isEmpty {
            VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                FieldLabel(title: "From the tab · tap to skip")
                FlowLayout(spacing: Theme.Spacing.s) {
                    ForEach(hints) { hint in
                        let isOn = accepted.contains(hint.id)
                        Chip(title: hint.label, icon: isOn ? .check : nil, isSelected: isOn) {
                            if isOn { accepted.remove(hint.id) } else { accepted.insert(hint.id) }
                        }
                        .overlay {
                            if !isOn {
                                RoundedRectangle(cornerRadius: Theme.Radius.chip, style: .continuous)
                                    .strokeBorder(Theme.border, lineWidth: Theme.Stroke.hairline)
                            }
                        }
                        .accessibilityHint("From the line: \(hint.line)")
                    }
                }
                Text(hints.map(\.line).reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
                    .map { "“\($0)”" }.joined(separator: "  ·  "))
                    .repsText(.caption)
                    .foregroundStyle(Theme.muted)
                    .lineLimit(2)
                    .accessibilityHidden(true)
            }
            .transition(.opacity)
        }
    }

    /// Replaces the offered hints, keeping any the user already accepted that are still there.
    private func offer(_ next: [IngestHints.Suggestion]) {
        guard next != hints else { return }
        let fresh = next.filter { hint in !hints.contains { $0.id == hint.id } }
        hints = next
        accepted.formIntersection(next.map(\.id))
        accepted.formUnion(fresh.map(\.id))
    }

    // MARK: Preview

    /// The text that would be imported, when the tab is text.
    private var activeText: String? {
        if typing { return pasted.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : pasted }
        if case .text(let text, _) = file { return text }
        return nil
    }

    @ViewBuilder
    private var preview: some View {
        if let text = activeText {
            // Typed text is already on screen in the editor, so only its sections are shown.
            TabTextPreview(text: text, showsText: !typing, height: Self.previewHeight, lineLimit: Self.previewLines)
                .transition(.opacity)
        } else if case .pdf(let data, _) = file {
            PDFPreview(data: data, knownPageCount: pageCount, height: Self.thumbnailHeight)
                .transition(.opacity)
        }
    }

    private var dropHighlight: some View {
        ZStack {
            Theme.scrim
            VStack(spacing: Theme.Spacing.m) {
                RepsIconView(.upload, size: Theme.Size.icon + 10).foregroundStyle(Theme.inkBright)
                Text("Drop to import").repsText(.title).foregroundStyle(Theme.inkBright)
            }
            .padding(Theme.Spacing.xxxl)
            .glassEffect(.regular, in: RoundedRectangle(cornerRadius: Theme.Radius.pill, style: .continuous))
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .transition(.opacity)
    }

    // MARK: Actions

    private func clearError() {
        if error != nil { error = nil }
    }

    private func fail(_ problem: TabImportError) {
        error = problem.errorDescription
        Haptics.shared.error()
    }

    /// Takes a picked, dropped, pasted or scanned tab, or shows why it cannot be used.
    private func receive(_ result: Result<ImportDraft, TabImportError>, haptic: Bool = true) {
        switch result {
        case .failure(let problem):
            fail(problem)
        case .success(let draft):
            if case .text(let text, fileName: nil) = draft.source {
                typing = true
                file = nil
                pasted = text
            } else {
                typing = false
                file = draft.source
            }
            pageCount = draft.pageCount
            recognizedText = draft.recognizedText
            hints = draft.hints
            accepted = Set(draft.hints.map(\.id))
            fill(title: draft.suggestedTitle, artist: draft.suggestedArtist)
            error = nil
            if haptic { Haptics.shared.tap() }
        }
    }

    /// Fills title and artist from a suggestion unless the user has typed their own.
    private func fill(title suggestedTitle: String?, artist suggestedArtist: String?) {
        if let suggestedTitle, title.trimmingCharacters(in: .whitespaces).isEmpty || title == generatedTitle {
            title = String(suggestedTitle.prefix(TabImport.titleLimit))
            generatedTitle = title
        }
        if artist.trimmingCharacters(in: .whitespaces).isEmpty || artist == generatedArtist {
            artist = String((suggestedArtist ?? "").prefix(TabImport.titleLimit))
            generatedArtist = artist
        }
    }

    private func submit() {
        let source: TabImportSource
        if typing {
            guard activeText != nil else {
                pasteFocused = true
                return fail(.missingTab)
            }
            source = .text(pasted, fileName: nil)
        } else {
            guard let file else { return fail(.missingTab) }
            source = file
        }
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else {
            focus = .title
            return fail(.missingTitle)
        }
        let performer = artist.trimmingCharacters(in: .whitespacesAndNewlines)
        let saved: Song?
        switch source {
        case .text(let text, let fileName):
            saved = store.importText(title: name, artist: performer.isEmpty ? nil : performer, text: text, fileName: fileName)
        case .pdf(let data, let fileName):
            saved = store.importPDF(title: name, artist: performer.isEmpty ? nil : performer, data: data, fileName: fileName,
                                    recognizedText: recognizedText)
        }
        guard let saved else { return fail(.saveFailed) }
        let chosen = hints.filter { accepted.contains($0.id) }
        if !chosen.isEmpty {
            store.updateSong(saved.id) { song in
                for hint in chosen {
                    switch hint {
                    case .capo(let fret, _): song.capo = fret
                    case .tuning(let name, _): song.tuning = name
                    case .tempo(let bpm, _): song.bpm = bpm
                    }
                }
            }
        }
        Haptics.shared.sessionLogged()
        dismiss()
        router.practice(songID: saved.id)
    }
}

// MARK: - Previews

/// The names of the sections the tab will be split into, and its text exactly as given, one
/// line per line. Nothing here changes what is imported.
private struct TabTextPreview: View {
    let text: String
    var showsText = true
    let height: CGFloat
    let lineLimit: Int

    var body: some View {
        let names = TabReader.parseSections(text).map(\.name)
        let lines = text.components(separatedBy: "\n")
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            FieldLabel(title: names.count == 1 ? "Section" : "Sections")
            ScrollView(.horizontal) {
                HStack(spacing: Theme.Spacing.xs + 2) {
                    ForEach(Array(names.enumerated()), id: \.offset) { _, name in Chip(title: name) }
                }
            }
            .scrollIndicators(.hidden)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Sections: \(names.joined(separator: ", "))")
            if showsText {
                FieldLabel(title: "Preview")
                ScrollView([.horizontal, .vertical]) {
                    Text(lines.count > lineLimit ? lines.prefix(lineLimit).joined(separator: "\n") : text)
                        .font(Typography.tabMono)
                        .foregroundStyle(Theme.ink)
                        .fixedSize()
                        .textSelection(.enabled)
                        .padding(Theme.Spacing.m)
                }
                .frame(maxWidth: .infinity, maxHeight: height, alignment: .topLeading)
                .background(Theme.tabPaper, in: RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous)
                    .strokeBorder(Theme.border, lineWidth: Theme.Stroke.hairline))
                .accessibilityLabel("Preview of the tab text")
                if lines.count > lineLimit {
                    Text("Showing the first \(lineLimit) of \(lines.count) lines. The whole tab is imported.")
                        .repsText(.caption)
                        .foregroundStyle(Theme.muted)
                }
            }
        }
    }
}

/// Plain text editing for tab: a text view with autocorrection, smart quotes, smart dashes and
/// smart insert/delete all off, so what is pasted or typed is what is imported.
private struct TabTextEditor: UIViewRepresentable {
    @Binding var text: String
    @Binding var isFocused: Bool

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> UITextView {
        let view = UITextView()
        view.delegate = context.coordinator
        view.backgroundColor = .clear
        view.textColor = UIColor(Theme.ink)
        view.tintColor = UIColor(Theme.inkBright)
        view.font = .monospacedSystemFont(ofSize: UIFont.preferredFont(forTextStyle: .footnote).pointSize, weight: .regular)
        view.adjustsFontForContentSizeCategory = true
        view.autocorrectionType = .no
        view.autocapitalizationType = .none
        view.spellCheckingType = .no
        view.smartQuotesType = .no
        view.smartDashesType = .no
        view.smartInsertDeleteType = .no
        view.keyboardDismissMode = .interactive
        view.alwaysBounceVertical = true
        view.accessibilityLabel = "Tab text"
        return view
    }

    func updateUIView(_ view: UITextView, context: Context) {
        context.coordinator.parent = self
        if view.text != text { view.text = text }
        if isFocused, !view.isFirstResponder, view.window != nil { view.becomeFirstResponder() }
    }

    final class Coordinator: NSObject, UITextViewDelegate {
        var parent: TabTextEditor
        init(_ parent: TabTextEditor) { self.parent = parent }

        func textViewDidChange(_ textView: UITextView) { parent.text = textView.text }
        func textViewDidBeginEditing(_ textView: UITextView) { parent.isFocused = true }
        func textViewDidEndEditing(_ textView: UITextView) { parent.isFocused = false }
    }
}

/// First page and size of a chosen PDF.
private struct PDFPreview: View {
    let data: Data
    var knownPageCount: Int?
    let height: CGFloat
    @State private var thumbnail: UIImage?
    @State private var pageCount = 0

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            FieldLabel(title: "Preview")
            HStack(spacing: Theme.Spacing.m) {
                Group {
                    if let thumbnail {
                        Image(uiImage: thumbnail).resizable().scaledToFit()
                    } else {
                        Theme.track
                    }
                }
                .frame(height: height)
                .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.small, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: Theme.Radius.small, style: .continuous)
                    .strokeBorder(Theme.border, lineWidth: Theme.Stroke.hairline))
                .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                    Text("PDF tab").repsText(.bodyStrong).foregroundStyle(Theme.ink)
                    Text("\(pageCount) \(pageCount == 1 ? "page" : "pages") · \(data.count.formatted(.byteCount(style: .file)))")
                        .repsText(.caption)
                        .foregroundStyle(Theme.muted)
                }
                Spacer(minLength: 0)
            }
        }
        .task(id: data) {
            guard let document = PDFDocument(data: data) else { return }
            pageCount = knownPageCount ?? document.pageCount
            thumbnail = document.page(at: 0)?.thumbnail(of: CGSize(width: height * 2, height: height * 2), for: .cropBox)
        }
    }
}

// MARK: - Open in Reps

extension View {
    /// Presents the import sheet for a text file, PDF or picture opened in Reps from Files or a share sheet.
    func importsOpenedTabFiles() -> some View { modifier(OpenedTabFileImporter()) }
}

private struct OpenedTabFileImporter: ViewModifier {
    @Environment(AppRouter.self) private var router
    @State private var request: ImportRequest?
    @State private var incoming: URL?
    @State private var showsDestinations = false
    @State private var problem: String?

    func body(content: Content) -> some View {
        content
            .onOpenURL { url in
                guard url.isFileURL else { return }
                let type = (try? url.resourceValues(forKeys: [.contentTypeKey]))?.contentType ?? UTType(filenameExtension: url.pathExtension)
                if type?.conforms(to: .pdf) == true || type?.conforms(to: .image) == true {
                    incoming = url
                    showsDestinations = true
                } else { importTab(url) }
            }
            .confirmationDialog("Open in Reps", isPresented: $showsDestinations, titleVisibility: .visible, presenting: incoming) { url in
                Button("Add to lesson notes") {
                    Task {
                        do {
                            let library = LessonLibrary.shared
                            let note = try await library.archive.add(file: url)
                            try await library.reload()
                            router.openedLesson = note
                            router.open(.notes)
                        } catch { problem = error.localizedDescription }
                    }
                }
                Button("Import as song tab") { importTab(url) }
            } message: { url in Text(url.lastPathComponent) }
            .sheet(item: $request) { ImportSheet(draft: $0.draft) }
            .toast($problem)
    }

    private func importTab(_ url: URL) {
        TabImport.draft(from: url) { result in
            switch result {
            case .success(let draft): request = ImportRequest(draft: draft)
            case .failure(let failure):
                problem = failure.errorDescription
                Haptics.shared.error()
            }
        }
    }
}

/// One presentation of the import sheet, optionally with a tab already in hand.
struct ImportRequest: Identifiable {
    let id = UUID()
    var draft: ImportDraft?
}

#if DEBUG
extension DebugLaunch {
    /// Runs sample data through the real ingest: pasted text, a text file, a PDF, or a file that must be refused.
    static func demoImport(_ kind: String) async -> Result<ImportDraft, TabImportError> {
        func loaded(_ data: Data, _ name: String?) async -> Result<ImportDraft, TabImportError> {
            do { return .success(ImportDraft(try await Ingest.document(fromFile: data, fileName: name))) }
            catch { return .failure(TabImportError(error)) }
        }
        switch kind {
        case "file": return await loaded(Data(sampleTab.utf8), "scarborough_fair.txt")
        case "latin1": return await loaded(sampleTab.replacingOccurrences(of: "Scarborough Fair", with: "Canción del Mariachi").data(using: .isoLatin1) ?? Data(), "cancion.txt")
        case "pdf":
            let page = CGRect(x: 0, y: 0, width: 612, height: 792)
            let data = UIGraphicsPDFRenderer(bounds: page).pdfData { context in
                context.beginPage()
                (sampleTab as NSString).draw(in: page.insetBy(dx: 48, dy: 48), withAttributes: [.font: UIFont.monospacedSystemFont(ofSize: 11, weight: .regular)])
            }
            return await loaded(data, "scarborough_fair.pdf")
        case "bad": return await loaded(Data([0x47, 0x50, 0x00, 0x01]), "riff.gp5")
        case "binary": return await loaded(Data([0x65, 0x7C, 0x00, 0x01, 0x02]), "riff.tab")
        default:
            do { return .success(ImportDraft(try Ingest.document(fromText: sampleTab))) }
            catch { return .failure(TabImportError(error)) }
        }
    }

    static let sampleTab = """
    Scarborough Fair
    Capo: 7th fret
    Tempo: 96 bpm

    [Intro]
    e|-----0-------0-----|-----0-------0-----|
    B|---1---1---1---1---|---3---3---3---3---|
    G|-2-------2---------|-2-------2---------|
    D|-------------------|-------------------|
    A|-0-----------------|-------------------|
    E|-------------------|-3-----------------|

    [Verse 1]
    Am           G         Am
    Are you going to Scarborough Fair
    e|-----0-------3-----|-----0-------------|
    B|---1---1---0---0---|---1---1-----------|
    G|-2-------0---------|-2-------2---------|

    [Chorus]
    C       Am      C   D    Am
    Parsley, sage, rosemary and thyme
    """
}
#endif
