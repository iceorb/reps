import SwiftUI

/// Section playback under the sheet (web `#reader-transport`): the wave listening to
/// the guitar, then play/stop, loop and speed. Shows the web's reason text when the section
/// cannot be played.
struct PlaybackTransport: View {
    @Environment(PracticePlayback.self) private var playback

    private typealias M = PracticeMetrics.Transport

    var body: some View {
        Group {
            if let reason = playback.unavailable {
                Text(reason)
                    .repsText(.caption)
                    .foregroundStyle(Theme.muted)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, Theme.Spacing.m + 2)
                    .transition(.opacity)
            } else {
                VStack(spacing: 0) {
                    PlaybackPattern()
                        .frame(height: M.stripHeight)
                        .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.small, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: Theme.Radius.small, style: .continuous)
                            .strokeBorder(Theme.border, lineWidth: Theme.Stroke.hairline))
                        .padding(.top, M.stripTop)
                        .padding(.bottom, M.stripBottom)
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: Theme.Spacing.s + 2) {
                            PlayButton()
                            Spacer(minLength: Theme.Spacing.s)
                            options
                        }
                        VStack(alignment: .leading, spacing: 0) {
                            PlayButton()
                            options
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(minHeight: M.rowHeight)
                }
                .accessibilityElement(children: .contain)
                .accessibilityLabel("Section playback")
                .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: playback.unavailable)
    }

    private var options: some View {
        HStack(spacing: M.optionGap) {
            LoopButton()
            Rectangle().fill(Theme.track).frame(width: Theme.Stroke.hairline, height: M.dividerHeight)
            SpeedMenu()
        }
        // Never squeezed: when the row is too narrow, the options drop under the play button.
        .fixedSize()
    }
}

/// The wave driven by the sampler's spectrum while a section plays.
struct PlaybackPattern: View {
    @Environment(PracticePlayback.self) private var playback

    var body: some View {
        let player = playback.player
        FlowWave(isActive: player.isPlaying, seconds: { _ in player.elapsed }, bands: { [playback] _ in playback.levels() })
    }
}

/// Play / stop: the light disc from the web with the glyph morphing between states and a ring
/// that breathes out on every downbeat.
struct PlayButton: View {
    var showsLabel = true
    var discSize: CGFloat = PracticeMetrics.Transport.disc
    var iconSize: CGFloat = PracticeMetrics.Transport.discIcon
    @Environment(PracticePlayback.self) private var playback

    var body: some View {
        let isPlaying = playback.isPlaying
        Button { playback.toggle() } label: {
            HStack(spacing: Theme.Spacing.s + 2) {
                PlayDisc(isPlaying: isPlaying, size: discSize, iconSize: iconSize, pulse: playback.downbeats)
                if showsLabel {
                    Text(isPlaying ? "Stop playback" : "Play section")
                        .repsText(.button)
                        .foregroundStyle(Theme.ink)
                        .contentTransition(.opacity)
                        .animation(.easeInOut(duration: 0.18), value: isPlaying)
                }
            }
            .padding(.trailing, showsLabel ? Theme.Spacing.s - 2 : 0)
            .frame(minWidth: Theme.Size.minTouch, minHeight: Theme.Size.minTouch)
            .contentShape(Rectangle())
        }
        .buttonStyle(.reps(.bare, haptic: .toggle))
        .disabled(!playback.canPlay)
        .accessibilityLabel(isPlaying ? "Stop playback" : "Play section")
    }
}

struct PlayDisc: View {
    let isPlaying: Bool
    var size: CGFloat = PracticeMetrics.Transport.disc
    var iconSize: CGFloat = PracticeMetrics.Transport.discIcon
    var pulse = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            if isPlaying, !reduceMotion {
                Circle()
                    .strokeBorder(Theme.primaryFill, lineWidth: Theme.Stroke.hairline)
                    .keyframeAnimator(initialValue: 0.0, trigger: pulse) { ring, value in
                        ring.scaleEffect(1 + 0.42 * value).opacity(value == 0 ? 0 : 0.7 * (1 - value))
                    } keyframes: { _ in
                        KeyframeTrack {
                            CubicKeyframe(0.0, duration: 0.001)
                            CubicKeyframe(1.0, duration: 0.5)
                            CubicKeyframe(0.0, duration: 0.001)
                        }
                    }
            }
            Circle().fill(Theme.primaryFill)
            ZStack {
                if isPlaying {
                    RepsIconView(.stop, size: iconSize).transition(glyphTransition)
                } else {
                    RepsIconView(.play, size: iconSize).transition(glyphTransition)
                }
            }
            .foregroundStyle(Theme.onPrimary)
        }
        .frame(width: size, height: size)
        .animation(reduceMotion ? .easeInOut(duration: 0.15) : Theme.Motion.pressUp, value: isPlaying)
    }

    private var glyphTransition: AnyTransition {
        reduceMotion ? .opacity : .scale(scale: 0.4).combined(with: .opacity)
    }
}

/// Loop toggle (web `.fr-audio-loop`); the arrows turn half a revolution each time it flips.
struct LoopButton: View {
    var showsLabel = true
    @Environment(PracticePlayback.self) private var playback
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var turns = 0.0

    var body: some View {
        let isLooping = playback.player.isLooping
        Button {
            playback.setLooping(!isLooping)
            turns += 0.5
        } label: {
            HStack(spacing: Theme.Spacing.xs + 2) {
                RepsIconView(.loop)
                    .rotationEffect(.degrees(reduceMotion ? 0 : turns * 360))
                if showsLabel { Text("Loop").repsText(.caption).lineLimit(1).fixedSize() }
            }
            .foregroundStyle(isLooping ? Theme.inkBright : Theme.muted)
            .padding(.horizontal, Theme.Spacing.s)
            .frame(minHeight: 30)
            .background(isLooping ? Theme.track : Theme.track.opacity(0),
                        in: RoundedRectangle(cornerRadius: Theme.Radius.chip, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Theme.Radius.chip, style: .continuous)
                .strokeBorder(isLooping ? Theme.borderStrong : Theme.borderStrong.opacity(0), lineWidth: Theme.Stroke.hairline))
            .frame(minWidth: Theme.Size.minTouch, minHeight: Theme.Size.minTouch)
            .contentShape(Rectangle())
            .animation(reduceMotion ? .easeInOut(duration: 0.15) : Theme.Motion.pressUp, value: isLooping)
            .animation(reduceMotion ? nil : .spring(duration: 0.5, bounce: 0.3), value: turns)
        }
        .buttonStyle(.reps(.bare, haptic: .toggle))
        .accessibilityLabel("Loop section")
        .accessibilityValue(isLooping ? "On" : "Off")
        .accessibilityAddTraits(.isToggle)
    }
}

/// Playback speed (web `.fr-audio-speed`): a native menu behind the web's quiet label.
struct SpeedMenu: View {
    @Environment(PracticePlayback.self) private var playback
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static func label(_ speed: Double) -> String {
        speed.formatted(.number.precision(.fractionLength(0...2))) + "×"
    }

    var body: some View {
        let speed = playback.player.speed
        Menu {
            Picker("Playback speed", selection: Binding(get: { speed }, set: { value in
                guard value != speed else { return }
                Haptics.shared.select()
                playback.setSpeed(value)
            })) {
                ForEach(TabPlayer.speeds, id: \.self) { value in
                    Text(Self.label(value)).tag(value)
                }
            }
        } label: {
            HStack(spacing: Theme.Spacing.xs) {
                Text(Self.label(speed))
                    .repsText(.caption)
                    .monospacedDigit()
                    .foregroundStyle(Theme.ink)
                    .contentTransition(reduceMotion ? .identity : .numericText(value: speed))
                    .animation(reduceMotion ? nil : .snappy(duration: 0.3), value: speed)
                RepsIconView(.chevron, size: PracticeMetrics.Transport.chevron).foregroundStyle(Theme.muted)
            }
            .frame(minWidth: Theme.Size.minTouch, minHeight: Theme.Size.minTouch)
            .contentShape(Rectangle())
        }
        .accessibilityLabel("Playback speed")
        .accessibilityValue(Self.label(speed))
    }
}
