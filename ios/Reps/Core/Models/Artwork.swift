import Foundation

/// Recording artwork for the starter songs (web `artwork.js`). Images live in the asset
/// catalog as `cover-<song id>`; links open the recording on Spotify.
struct Artwork: Hashable, Sendable {
    let assetName: String
    let album: String
    let artist: String
    let url: URL

    private static let aboutYou = Artwork(
        assetName: "cover-about-you-the-1975", album: "Being Funny In A Foreign Language", artist: "The 1975",
        url: URL(string: "https://open.spotify.com/track/1fDFHXcykq4iw8Gg7s5hG9")!)

    private static let heyJude = Artwork(
        assetName: "cover-hey-jude-the-beatles", album: "1", artist: "The Beatles",
        url: URL(string: "https://open.spotify.com/track/0aym2LBJBk9DAYuHHutrIl")!)

    static let catalog: [String: Artwork] = [
        "ive-seen-it-olivia-dean": Artwork(
            assetName: "cover-ive-seen-it-olivia-dean", album: "The Art of Loving", artist: "Olivia Dean",
            url: URL(string: "https://open.spotify.com/track/6tHVEMyRfxGgQuXRzl2yOF")!),
        "hey-jude-the-beatles": heyJude,
        "hey-jude-beginner": heyJude,
        "watchtower-jimi-hendrix": Artwork(
            assetName: "cover-watchtower-jimi-hendrix", album: "Electric Ladyland", artist: "The Jimi Hendrix Experience",
            url: URL(string: "https://open.spotify.com/track/2aoo2jlRnM3A0NyLQqMN2f")!),
        "ode-to-joy": Artwork(
            assetName: "cover-ode-to-joy", album: "Ode to Joy (From Beethoven's Symphony No. 9, Op. 125) - Single", artist: "Igor Levit",
            url: URL(string: "https://open.spotify.com/track/7IQGIwHP35AZUfqP8zZf0N")!),
        "seasons-wave-to-earth": Artwork(
            assetName: "cover-seasons-wave-to-earth", album: "summer flows 0.02 - EP", artist: "wave to earth",
            url: URL(string: "https://open.spotify.com/track/0aVd7QiY8BstysHb62c5Fi")!),
        "about-you-the-1975": aboutYou,
        "about-you-easy": aboutYou,
        "about-you-johnmp": aboutYou,
        "kilby-girl-the-backseat-lovers": Artwork(
            assetName: "cover-kilby-girl-the-backseat-lovers", album: "When We Were Friends", artist: "The Backseat Lovers",
            url: URL(string: "https://open.spotify.com/track/1170VohRSx6GwE6QDCHPPH")!),
        "moving-voices": Artwork(
            assetName: "cover-moving-voices", album: "Moving Voices", artist: "Reps Guitar Studies",
            url: URL(string: "https://archive.org/details/newimprovedmetho00carc")!),
        "first-position": Artwork(
            assetName: "cover-first-position", album: "First Position", artist: "Reps Guitar Studies",
            url: URL(string: "https://archive.org/details/newimprovedmetho00carc")!),
        "greensleeves": Artwork(
            assetName: "cover-greensleeves", album: "The Ultimate Guitar Collection", artist: "Julian Bream",
            url: URL(string: "https://open.spotify.com/track/2cbuL8X3QSPUvyG8zaSgRm")!),
    ]

    /// "Simplified guitar accompaniment · Hear the recording" links (web `drawScore`).
    static let recordingTracks: [String: URL] = catalog.filter { id, _ in
        ["ive-seen-it-olivia-dean", "hey-jude-the-beatles", "hey-jude-beginner", "watchtower-jimi-hendrix",
         "seasons-wave-to-earth", "kilby-girl-the-backseat-lovers", "about-you-the-1975",
         "about-you-easy", "about-you-johnmp"].contains(id)
    }.mapValues(\.url)

    /// Spotify search for a song with no known recording.
    static func spotifySearch(title: String, artist: String?) -> URL? {
        let phrase = [title, artist ?? ""].joined(separator: " ").trimmingCharacters(in: .whitespaces)
        guard !phrase.isEmpty,
              let path = phrase.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed.subtracting(CharacterSet(charactersIn: "/")))
        else { return nil }
        return URL(string: "https://open.spotify.com/search/" + path)
    }
}
