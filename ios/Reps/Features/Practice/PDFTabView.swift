import PDFKit
import SwiftUI

/// A PDF tab, continuous and fitted to the width (web `.pdf-viewer`).
struct PDFTabView: UIViewRepresentable {
    let url: URL

    func makeUIView(context: Context) -> PDFView {
        let view = PDFView()
        view.displayMode = .singlePageContinuous
        view.displayDirection = .vertical
        view.autoScales = true
        view.pageShadowsEnabled = false
        view.backgroundColor = UIColor(Theme.tabPaper)
        view.document = PDFDocument(url: url)
        return view
    }

    func updateUIView(_ view: PDFView, context: Context) {
        guard view.document?.documentURL != url else { return }
        view.document = PDFDocument(url: url)
    }
}

/// The PDF song's reader inside the card: the web's "Open full PDF" link, then the pages.
struct PDFTabPanel: View {
    let song: Song
    var onOpen: () -> Void
    @Environment(LibraryStore.self) private var store

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            if let url = store.pdfURL(for: song) {
                Button(action: onOpen) {
                    Text("Open full PDF")
                        .repsText(.callout)
                        .underline()
                        .foregroundStyle(Theme.inkBright)
                        .frame(minHeight: Theme.Size.minTouch - Theme.Spacing.m)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.repsBare)
                .accessibilityHint("Opens the PDF full screen")
                PDFTabView(url: url)
                    .frame(height: PracticeMetrics.Viewer.pdfHeight)
                    .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.small, style: .continuous))
                    .accessibilityLabel("PDF tab")
            } else {
                Text("This PDF is no longer on this device. Import it again to read it here.")
                    .repsText(.callout)
                    .foregroundStyle(Theme.muted)
            }
            SectionAnnotationsView(song: song, sectionIndex: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
