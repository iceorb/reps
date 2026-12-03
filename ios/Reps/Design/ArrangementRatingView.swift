import SwiftUI

/// Labels the playable arrangement wherever the player chooses a song.
struct ArrangementRatingView: View {
    let rating: ArrangementRating

    var body: some View {
        if !rating.summary.isEmpty {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: Theme.Spacing.s) { labels }
                    .fixedSize(horizontal: true, vertical: true)
                VStack(alignment: .leading, spacing: Theme.Spacing.xs) { labels }
            }
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(rating.accessibilityDescription)
        }
    }

    @ViewBuilder private var labels: some View {
        if let difficulty = rating.difficulty {
            HStack(spacing: 6) {
                if let level = rating.level {
                    HStack(alignment: .bottom, spacing: 2) {
                        ForEach(1...ArrangementRatings.catalog.difficulties.count, id: \.self) { step in
                            RoundedRectangle(cornerRadius: 1)
                                .fill(step <= level ? Theme.ink : Theme.borderStrong)
                                .frame(width: 3, height: CGFloat(3 + 2 * step))
                        }
                    }
                }
                Text(difficulty).repsText(.caption).foregroundStyle(Theme.ink)
            }
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(Theme.track, in: RoundedRectangle(cornerRadius: Theme.Radius.chip))
        }
        if let style = rating.playingStyle {
            Text(style).repsText(.caption).foregroundStyle(Theme.muted)
        }
    }
}
