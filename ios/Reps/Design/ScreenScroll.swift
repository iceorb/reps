import SwiftUI

/// Scroll container shared by the main screens: header, an optional full-bleed band (the
/// Library shelf, the Practice song strip), then cards capped to readable width.
struct ScreenScroll<Header: View, Shelf: View, Content: View>: View {
    @ViewBuilder var header: Header
    @ViewBuilder var shelf: Shelf
    @ViewBuilder var content: Content

    var body: some View {
        ScrollView {
            VStack(spacing: Theme.Spacing.l) {
                header
                shelf
                VStack(spacing: Theme.Spacing.cardGap) { content }
                    .readableContent()
                    .padding(.bottom, Theme.Spacing.xxxl)
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Theme.stage)
    }
}

extension ScreenScroll where Shelf == EmptyView {
    init(@ViewBuilder header: () -> Header, @ViewBuilder content: () -> Content) {
        self.init(header: header, shelf: { EmptyView() }, content: content)
    }
}
