import SwiftUI

/// Sheet chrome: condensed title, glass close button, scrolling content on the panel colour,
/// and an optional footer pinned above the keyboard. Measures its own width, so content lays
/// out for the sheet and not for the window behind it.
struct SheetScaffold<Content: View, Footer: View>: View {
    let title: String
    var detents: Set<PresentationDetent>
    let content: Content
    let footer: Footer
    @Environment(\.dismiss) private var dismiss

    init(title: String, detents: Set<PresentationDetent> = [.medium, .large],
         @ViewBuilder content: () -> Content, @ViewBuilder footer: () -> Footer) {
        self.title = title
        self.detents = detents
        self.content = content()
        self.footer = footer()
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Spacing.l) { content }
                    .padding(Theme.Spacing.xl)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Theme.panel)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if Footer.self != EmptyView.self {
                    footer
                        .padding(.horizontal, Theme.Spacing.xl)
                        .padding(.vertical, Theme.Spacing.m)
                        .frame(maxWidth: .infinity)
                        .background(Theme.panel)
                        .overlay(alignment: .top) { Rectangle().fill(Theme.border).frame(height: Theme.Stroke.hairline) }
                }
            }
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Text(title).repsText(.title).foregroundStyle(Theme.inkBright)
                }
                ToolbarItem(placement: .cancellationAction) {
                    Button { dismiss() } label: { RepsIconView(.close) }
                        .accessibilityLabel("Close")
                }
            }
            .navigationBarTitleDisplayMode(.inline)
        }
        .measuresLayoutClass()
        .presentationDetents(detents)
        .presentationBackground(Theme.panel)
    }
}

extension SheetScaffold where Footer == EmptyView {
    init(title: String, detents: Set<PresentationDetent> = [.medium, .large], @ViewBuilder content: () -> Content) {
        self.init(title: title, detents: detents, content: content) { EmptyView() }
    }
}
