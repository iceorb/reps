import PhotosUI
import PDFKit
import SwiftUI

@MainActor
@Observable
final class LessonLibrary {
    static let shared = LessonLibrary()
    let archive = LessonArchive()
    private(set) var notes = [LessonHandout]()
    private(set) var folderName: String?
    private(set) var isRefreshing = false
    private(set) var archiveIssue: String?
    var folderIssue: String?
    @ObservationIgnored private var refreshAgain = false

    func reload() async throws {
        (notes, folderName) = try await archive.contents()
        archiveIssue = await archive.loadWarning
    }

    func refresh() async {
        if isRefreshing { refreshAgain = true; return }
        isRefreshing = true
        defer { isRefreshing = false }
        repeat {
            refreshAgain = false
            do {
                try await reload()
                let failures = try await archive.refresh()
                try await reload()
                folderIssue = failures.isEmpty ? nil : "Couldn’t import \(failures.joined(separator: ", ")). Pull down to try again."
            } catch is CancellationError {
                try? await reload()
            } catch {
                try? await reload()
                folderIssue = error.localizedDescription
            }
        } while refreshAgain && !Task.isCancelled
    }
}

struct LessonNotesScreen: View {
    private let library = LessonLibrary.shared
    @Environment(AppRouter.self) private var router
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.layoutClass) private var layout
    @State private var picker: PickerKind = .files
    @State private var picking = false
    @State private var pickingPhoto = false
    @State private var photo: PhotosPickerItem?
    @State private var opened: LessonHandout?
    @State private var deleting: LessonHandout?
    @State private var busy = false
    @State private var error: String?

    private enum PickerKind { case files, folder }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Spacing.xl) {
                PageHeader(title: "Lesson notes") {
                    Menu {
                        Button("Import from Files", systemImage: "doc.badge.plus") { pick(.files) }
                        Button("Choose a photo", systemImage: "photo") { pickingPhoto = true }
                    } label: {
                        Label("Add notes", systemImage: "plus")
                    }
                    .buttonStyle(.repsPrimary)
                    .disabled(busy)
                    .accessibilityIdentifier("add-lesson-notes")
                }
                folderRow
                if busy { ProgressView("Importing…").repsText(.caption) }
                ForEach([library.archiveIssue, library.folderIssue].compactMap { $0 }, id: \.self) { issue in
                    Label(issue, systemImage: "exclamationmark.circle").repsText(.callout).foregroundStyle(Theme.muted)
                }
                if !library.notes.isEmpty {
                    Text("\(library.notes.count) \(library.notes.count == 1 ? "handout" : "handouts")")
                        .repsText(.eyebrow).foregroundStyle(Theme.muted).accessibilityAddTraits(.isHeader)
                    LazyVGrid(columns: [GridItem(layout.isCompact || typeSize.isAccessibilitySize ? .flexible() : .adaptive(minimum: 285), spacing: Theme.Spacing.m)],
                              alignment: .leading, spacing: Theme.Spacing.m) {
                        ForEach(library.notes) { note in
                            Button { opened = note } label: {
                                LessonTile(note: note, pdf: library.archive.pdf(note))
                            }
                            .buttonStyle(.repsBare)
                            .contextMenu {
                                Button("Remove from Notes", systemImage: "trash", role: .destructive) { deleting = note }
                            }
                            .accessibilityHint("Opens the handout for reading or writing")
                            .accessibilityAction(named: "Remove from Notes") { deleting = note }
                        }
                    }
                } else if !busy && !library.isRefreshing && library.archiveIssue == nil {
                    VStack(alignment: .leading, spacing: Theme.Spacing.m) {
                        Image(systemName: "pencil.and.outline").font(.largeTitle).foregroundStyle(Theme.muted)
                        Text("Your first handout").repsText(.title)
                        Text("Import a PDF or photo, then write on it with your finger or Apple Pencil.")
                            .repsText(.callout).foregroundStyle(Theme.muted)
                        Button("Import a handout") { pick(.files) }.buttonStyle(.repsPlain)
                    }
                    .padding(Theme.Spacing.xl).frame(maxWidth: .infinity, alignment: .leading)
                    .background(Theme.panel, in: RoundedRectangle(cornerRadius: Theme.Radius.card))
                }
            }
            .readableContent()
            .padding(.bottom, Theme.Size.floatingChrome)
        }
        .foregroundStyle(Theme.ink)
        .refreshable { await library.refresh() }
        .task(id: router.selectedTab) {
            guard router.selectedTab == .notes else { return }
            await library.refresh()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active && router.selectedTab == .notes { Task { await library.refresh() } }
        }
        .onChange(of: router.openedLesson, initial: true) { _, lesson in
            if let lesson { opened = lesson; router.openedLesson = nil }
        }
        .fileImporter(isPresented: $picking, allowedContentTypes: picker == .folder ? [.folder] : [.pdf, .image],
                      allowsMultipleSelection: picker == .files) { result in
            switch result {
            case .success(let urls):
                if picker == .folder, let url = urls.first { link(url) } else { importFiles(urls) }
            case .failure(let failure): if !failure.isUserCancelled { error = failure.localizedDescription }
            }
        }
        .photosPicker(isPresented: $pickingPhoto, selection: $photo, matching: .images)
        .onChange(of: photo) { _, item in
            guard let item else { return }
            busy = true
            Task {
                defer { busy = false; photo = nil }
                do {
                    guard let data = try await item.loadTransferable(type: Data.self) else { throw IngestError.badImage }
                    let formatter = Date.FormatStyle().year().month(.abbreviated).day()
                    let name = "Lesson photo \(Date().formatted(formatter)).\(item.supportedContentTypes.first?.preferredFilenameExtension ?? "jpg")"
                    opened = try await library.archive.add(data: data, name: name)
                    try await library.reload()
                } catch { self.error = error.localizedDescription }
            }
        }
        .fullScreenCover(item: $opened) { note in LessonReader(note: note, archive: library.archive) }
        .alert("Lesson notes", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("OK") { error = nil }
        } message: { Text(error ?? "") }
        .confirmationDialog("Remove this handout?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                            presenting: deleting) { note in
            Button("Remove from Notes", role: .destructive) {
                Task {
                    do { try await library.archive.remove(note); try await library.reload() }
                    catch { self.error = error.localizedDescription }
                }
            }
        } message: { _ in Text("This removes your copy and its handwriting from this device.") }
    }

    private var folderRow: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: Theme.Spacing.s))
            : AnyLayout(HStackLayout(spacing: Theme.Spacing.m))
        return layout {
            HStack(alignment: .top, spacing: Theme.Spacing.m) {
                Image(systemName: "folder").font(.title3).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(library.folderName ?? "Teacher folder").repsText(.bodyStrong)
                    Text(library.folderName == nil ? "Connect a shared folder to receive lesson handouts." : "New handouts appear when you open Notes.")
                        .repsText(.caption).foregroundStyle(Theme.muted)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: Theme.Spacing.s) {
                if library.isRefreshing && library.folderName != nil { ProgressView().controlSize(.small) }
                if library.folderName != nil {
                    Menu {
                        Button("Refresh handouts", systemImage: "arrow.clockwise") { Task { await library.refresh() } }
                        Button("Choose another folder", systemImage: "folder") { pick(.folder) }
                        Button("Disconnect folder", systemImage: "link.badge.minus") {
                            Task {
                                do { try await library.archive.unlink(); try await library.reload(); library.folderIssue = nil }
                                catch { self.error = error.localizedDescription }
                            }
                        }
                    } label: {
                        if typeSize.isAccessibilitySize {
                            Label("Folder options", systemImage: "ellipsis.circle").repsText(.button).frame(minHeight: 44)
                        } else { Image(systemName: "ellipsis").frame(width: 44, height: 44) }
                    }
                    .accessibilityLabel("Teacher folder options")
                } else {
                    Button("Connect") { pick(.folder) }.buttonStyle(.repsPlain)
                        .accessibilityLabel("Connect teacher folder")
                }
            }
        }
        .padding(.vertical, Theme.Spacing.s)
        .overlay(alignment: .bottom) { Divider().overlay(Theme.border) }
    }

    private func pick(_ kind: PickerKind) { picker = kind; picking = true }
    private func link(_ url: URL) {
        Task {
            do { try await library.archive.link(url); await library.refresh() }
            catch { self.error = error.localizedDescription }
        }
    }
    private func importFiles(_ urls: [URL]) {
        busy = true
        Task {
            defer { busy = false }
            var imported: LessonHandout?
            var failures = [String]()
            for url in urls {
                do { imported = try await library.archive.add(file: url) }
                catch { failures.append("\(url.lastPathComponent) — \(error.localizedDescription)") }
            }
            do { try await library.reload() } catch { failures.append(error.localizedDescription) }
            if !failures.isEmpty { error = failures.joined(separator: "\n") }
            else if urls.count == 1 { opened = imported }
        }
    }
}

private struct LessonTile: View {
    let note: LessonHandout
    let pdf: URL
    @State private var thumbnail: UIImage?
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        HStack(spacing: Theme.Spacing.m) {
            Group {
                if let thumbnail { Image(uiImage: thumbnail).resizable().scaledToFit() }
                else { Image(systemName: "doc.text").foregroundStyle(Theme.muted) }
            }
            .frame(width: 52, height: 65).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 5) {
                Text(note.title).repsText(.bodyStrong).foregroundStyle(Theme.inkBright).lineLimit(typeSize.isAccessibilitySize ? nil : 2).truncationMode(.middle)
                Text("\(note.pages) \(note.pages == 1 ? "page" : "pages") · \(note.added.formatted(date: .abbreviated, time: .omitted))")
                    .repsText(.caption).foregroundStyle(Theme.muted)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(.caption).foregroundStyle(Theme.muted)
        }
        .padding(Theme.Spacing.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.panel, in: RoundedRectangle(cornerRadius: Theme.Radius.card))
        .accessibilityElement(children: .combine)
        .task(id: pdf) {
            let url = pdf
            thumbnail = await Task.detached {
                PDFDocument(url: url)?.page(at: 0)?.thumbnail(of: CGSize(width: 105, height: 130), for: .cropBox)
            }.value
        }
    }
}
