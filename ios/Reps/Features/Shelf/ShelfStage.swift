import SwiftUI
import UIKit

/// The black stage: a diagonal row of jewel cases that flicks, settles on detents, lifts the
/// selected case and opens it. Drawing is a `Canvas`; touch, pointer and scroll input come
/// through a UIKit surface so the page's vertical scroll keeps working around it.
struct ShelfStage: View {
    let model: ShelfStageModel
    let songs: [Song]
    let selection: Song.ID?
    let actionTitle: String
    /// Space at the top covered by floating controls; the row stays below it.
    var topInset: CGFloat = 0

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var hasAppeared = false
    @State private var isInView = true
    @State private var appearedAt = Date.distantPast

    private var items: [ShelfStageModel.Item] { songs.map { .init(id: $0.id, title: $0.title, cover: $0.artwork?.assetName) } }
    private var isLive: Bool { hasAppeared && isInView && scenePhase == .active }

    var body: some View {
        ShelfCanvas(model: model)
            .overlay { ShelfTouchSurface(model: model) }
            .onGeometryChange(for: CGSize.self, of: { $0.size }) { model.setSize($0, topInset: topInset) }
            .onChange(of: topInset) { _, inset in model.setSize(model.layout.size, topInset: inset) }
            .onAppear {
                model.reduceMotion = reduceMotion
                model.sync(items: items, selectedID: selection, animated: false)
                appearedAt = .now
                hasAppeared = true
            }
            #if DEBUG
            .task {
                try? await Task.sleep(for: .milliseconds(900))
                model.applyDebugOverrides()
            }
            #endif
            .onDisappear { hasAppeared = false }
            .onScrollVisibilityChange(threshold: 0.02) { isInView = $0 }
            .onChange(of: isLive, initial: true) { _, live in model.setActive(live) }
            .onChange(of: items) { _, items in model.sync(items: items, selectedID: selection, animated: true) }
            .onChange(of: selection) { _, selection in
                model.sync(items: items, selectedID: selection, animated: true,
                           quiet: Date.now.timeIntervalSince(appearedAt) < 0.4)
            }
            .onChange(of: reduceMotion) { _, reduce in model.reduceMotion = reduce }
            .focusable()
            .onKeyPress(.leftArrow) { model.step(by: -1); return .handled }
            .onKeyPress(.rightArrow) { model.step(by: 1); return .handled }
            .onKeyPress(.return) { model.activateFocused(); return .handled }
            .onKeyPress(.space) { model.activateFocused(); return .handled }
            .accessibilityElement()
            .accessibilityLabel("Song shelf")
            .accessibilityValue(focusDescription)
            .accessibilityHint("Swipe up or down to browse cases. Double tap to select, then again to \(actionTitle.lowercased()).")
            .accessibilityAddTraits(.isButton)
            .accessibilityAdjustableAction { direction in
                model.step(by: direction == .increment ? 1 : -1)
            }
            .accessibilityAction { model.activateFocused() }
    }

    private var focusDescription: String {
        guard songs.indices.contains(model.focusIndex) else { return "" }
        let song = songs[model.focusIndex]
        let name = song.title + (song.artist.map { " by \($0)" } ?? "")
        return "\(name), \(model.focusIndex + 1) of \(songs.count)" + (song.id == selection ? ", selected" : "")
    }
}

/// Redraws whenever the model publishes a frame.
private struct ShelfCanvas: View {
    let model: ShelfStageModel

    var body: some View {
        let _ = model.frameCount
        let scene = model.scene()
        Canvas(opaque: true) { context, size in
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Theme.stage))
            var stage = context
            stage.opacity = scene.fade
            for (pose, cover) in zip(scene.poses, scene.covers) {
                CaseRenderer.drawReflection(pose, cover: cover, in: stage, floor: Theme.stage)
            }
            for index in scene.poses.indices {
                CaseRenderer.draw(scene.poses[index], title: scene.titles[index], cover: scene.covers[index], in: stage)
            }
        }
    }
}

/// Touch-down, pan, pointer hover and trackpad/wheel scrolling for the stage.
private struct ShelfTouchSurface: UIViewRepresentable {
    let model: ShelfStageModel

    func makeCoordinator() -> Coordinator { Coordinator(model: model) }

    func makeUIView(context: Context) -> SurfaceView {
        let view = SurfaceView()
        view.backgroundColor = .clear
        view.model = model
        let coordinator = context.coordinator

        // Zero-delay press: the case gives on touch-down, and a release in place is the tap.
        let press = UILongPressGestureRecognizer(target: coordinator, action: #selector(Coordinator.press))
        press.minimumPressDuration = 0
        press.cancelsTouchesInView = false
        press.delegate = coordinator
        coordinator.pressRecognizer = press

        let pan = UIPanGestureRecognizer(target: coordinator, action: #selector(Coordinator.pan))
        pan.maximumNumberOfTouches = 1
        pan.allowedScrollTypesMask = .all
        pan.delegate = coordinator

        let hover = UIHoverGestureRecognizer(target: coordinator, action: #selector(Coordinator.hover))
        hover.delegate = coordinator

        [press, pan, hover].forEach(view.addGestureRecognizer)
        return view
    }

    func updateUIView(_ view: SurfaceView, context: Context) {
        view.model = model
    }

    final class SurfaceView: UIView {
        weak var model: ShelfStageModel?

        override func layoutSubviews() {
            super.layoutSubviews()
            model?.orientation = window?.windowScene?.effectiveGeometry.interfaceOrientation ?? .portrait
        }
    }

    @MainActor
    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        let model: ShelfStageModel
        weak var pressRecognizer: UIGestureRecognizer?
        private var pressOrigin = CGPoint.zero
        private var pressDropped = false
        private static let tapSlop: CGFloat = 10

        init(model: ShelfStageModel) { self.model = model }

        @objc func press(_ recognizer: UILongPressGestureRecognizer) {
            let point = recognizer.location(in: recognizer.view)
            // Measured on screen: when the page scrolls, the stage rides along under the finger, so
            // in its own coordinates a scroll looks like a press held still and would open the case.
            let onScreen = recognizer.location(in: nil)
            switch recognizer.state {
            case .began:
                pressOrigin = onScreen
                pressDropped = false
                model.touchDown(at: point)
            case .changed:
                guard !pressDropped else { return }
                if hypot(onScreen.x - pressOrigin.x, onScreen.y - pressOrigin.y) > Self.tapSlop {
                    pressDropped = true
                    model.touchUp(at: point, cancelled: true)
                } else {
                    model.touchMoved(to: point)
                }
            case .ended: if !pressDropped { model.touchUp(at: point, cancelled: false) }
            case .cancelled, .failed: if !pressDropped { model.touchUp(at: point, cancelled: true) }
            default: break
            }
        }

        @objc func pan(_ recognizer: UIPanGestureRecognizer) {
            switch recognizer.state {
            case .began:
                recognizer.setTranslation(.zero, in: recognizer.view)
                model.panBegan()
            case .changed: model.panChanged(translation: recognizer.translation(in: recognizer.view).x)
            case .ended: model.panEnded(velocity: recognizer.velocity(in: recognizer.view).x)
            case .cancelled, .failed: model.panEnded(velocity: 0)
            default: break
            }
        }

        @objc func hover(_ recognizer: UIHoverGestureRecognizer) {
            switch recognizer.state {
            case .began, .changed: model.hover(at: recognizer.location(in: recognizer.view))
            default: model.hover(at: nil)
            }
        }

        // Horizontal drags flick the shelf; vertical ones are left to the page.
        func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
            guard let pan = recognizer as? UIPanGestureRecognizer else { return true }
            let velocity = pan.velocity(in: pan.view)
            if velocity != .zero { return abs(velocity.x) > abs(velocity.y) }
            let travel = pan.translation(in: pan.view)
            return abs(travel.x) > abs(travel.y)
        }

        func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
            recognizer === pressRecognizer || other === pressRecognizer || recognizer is UIHoverGestureRecognizer
        }
    }
}
