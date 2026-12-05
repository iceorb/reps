import AVKit
import SwiftUI
import UniformTypeIdentifiers
import WebKit

struct BackingVideoCard: View {
    let song: Song
    @Environment(AppRouter.self) private var router
    @State private var player: AVPlayer?
    @State private var scopedFile: ScopedMovieFile?
    @State private var showingImporter = false
    @State private var tutorial = false
    @State private var targetBPM = 96
    @State private var message: String?

    private var tutorialID: String? {
        if let url = StarterCatalog.tutorialURL(for: song),
           let id = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "v" })?.value,
           id.range(of: #"^[A-Za-z0-9_-]{11}$"#, options: .regularExpression) != nil { return id }
        return ["about-you-the-1975", "about-you-easy"].contains(song.id) ? "SEWxRS8Hd8k" : nil
    }

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: Theme.Spacing.m) {
                Text("Backing video").repsText(.title)
                HStack {
                    if tutorialID != nil {
                        Button(tutorial ? "Close tutorial" : "Play tutorial") { releaseMovie(); tutorial.toggle() }
                    }
                    Button("Choose video") { showingImporter = true }
                }
                if tutorial, let tutorialID {
                    TutorialVideo(videoID: tutorialID).id(tutorialID).frame(minHeight: 260)
                }
                if let player {
                    VideoPlayer(player: player)
                        .aspectRatio(16 / 9, contentMode: .fit)
                        .onReceive(player.publisher(for: \.defaultRate)) { rate in
                            targetBPM = Int((Float(max(1, song.bpm)) * rate).rounded())
                        }
                    Text("Original speed · \(song.bpm) BPM from the song sheet")
                        .repsText(.caption).foregroundStyle(Theme.muted)
                    Stepper("Estimated \(targetBPM) BPM", value: $targetBPM,
                            in: max(1, song.bpm / 4)...max(2, song.bpm * 2))
                        .monospacedDigit()
                        .onChange(of: targetBPM) { _, bpm in
                            let rate = Float(bpm) / Float(max(1, song.bpm))
                            player.defaultRate = rate
                            if player.rate != 0 { player.rate = rate }
                        }
                    HStack {
                        Button("Original tempo") { targetBPM = song.bpm }
                        Spacer()
                        Button("Remove video") { releaseMovie() }
                    }
                }
                if let message {
                    Text(message).repsText(.caption).foregroundStyle(Theme.muted)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .fileImporter(isPresented: $showingImporter, allowedContentTypes: [.movie]) { result in
            do {
                let url = try result.get()
                try openMovie(url)
            } catch let error as NSError where error.code == NSUserCancelledError {
                return
            } catch { message = error.localizedDescription }
        }
        .onDisappear {
            if router.selectedTab != .practice || router.selectedSongID != song.id { releaseMovie() }
        }
    }

    private func openMovie(_ url: URL) throws {
        let session = AVAudioSession.sharedInstance()
        if !AudioHub.shared.practiceInputActive {
            try session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
        }
        try session.setActive(true)
        releaseMovie()
        scopedFile = ScopedMovieFile(url)
        let item = AVPlayerItem(url: url)
        item.audioTimePitchAlgorithm = .timeDomain
        let movie = AVPlayer(playerItem: item)
        movie.audiovisualBackgroundPlaybackPolicy = .continuesIfPossible
        movie.preventsDisplaySleepDuringVideoPlayback = false
        AudioHub.shared.backingPlayer = movie
        player = movie
        tutorial = false
        targetBPM = song.bpm
        message = url.lastPathComponent
    }

    private func releaseMovie() {
        player?.pause()
        player?.replaceCurrentItem(with: nil)
        if AudioHub.shared.backingPlayer === player { AudioHub.shared.backingPlayer = nil }
        player = nil
        scopedFile = nil
        message = nil
    }
}

private final class ScopedMovieFile {
    let url: URL
    let scoped: Bool

    init(_ url: URL) {
        self.url = url
        scoped = url.startAccessingSecurityScopedResource()
    }

    deinit { if scoped { url.stopAccessingSecurityScopedResource() } }
}

private struct TutorialVideo: UIViewRepresentable {
    let videoID: String
    final class Coordinator: NSObject, WKUIDelegate {
        func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                     for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
            if navigationAction.targetFrame == nil, let url = navigationAction.request.url,
               url.scheme == "https", url.host == "www.youtube.com" {
                UIApplication.shared.open(url)
            }
            return nil
        }
    }
    func makeCoordinator() -> Coordinator { Coordinator() }
    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.allowsInlineMediaPlayback = true
        let web = WKWebView(frame: .zero, configuration: configuration)
        web.uiDelegate = context.coordinator
        if let url = Bundle.main.url(forResource: "performance-video", withExtension: "html"),
           let html = try? String(contentsOf: url, encoding: .utf8) {
            let page = html.replacingOccurrences(of: #"data-video-id="""#, with: "data-video-id=\"\(videoID)\"")
            web.loadHTMLString(page, baseURL: URL(string: "https://com.iceorb.reps"))
        }
        return web
    }

    func updateUIView(_ web: WKWebView, context: Context) {}
    static func dismantleUIView(_ web: WKWebView, coordinator: Coordinator) { web.pauseAllMediaPlayback() }
}
