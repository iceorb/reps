import QuartzCore
import SwiftUI

/// A damped spring integrated in fixed sub-steps, so it can be retargeted mid-flight and keeps
/// whatever velocity a gesture hands it.
struct ShelfSpring {
    var value = 0.0
    var velocity = 0.0
    var target = 0.0

    var isSettled: Bool { abs(value - target) < 0.0008 && abs(velocity) < 0.01 }

    mutating func step(_ dt: Double, stiffness: Double, ratio: Double) {
        if isSettled {
            value = target
            velocity = 0
            return
        }
        let damping = 2 * ratio * stiffness.squareRoot()
        var remaining = dt
        while remaining > 0 {
            let slice = min(remaining, 1.0 / 240)
            velocity += (-stiffness * (value - target) - damping * velocity) * slice
            value += velocity * slice
            remaining -= slice
        }
    }

    mutating func snap() {
        value = target
        velocity = 0
    }
}

/// Per-case animated state. Only cases that are lifted, hovered, pressed or opening have one.
struct CaseDynamics {
    var lift = ShelfSpring()
    var hover = ShelfSpring()
    var press = ShelfSpring()
    var open = ShelfSpring()
    /// Where the finger sits on the lid, -1...1 on each axis.
    var pressPoint = CGPoint.zero

    var isIdle: Bool {
        [lift, hover, press, open].allSatisfy { $0.isSettled && $0.target == 0 }
    }

    /// Returns true while anything is still moving.
    mutating func step(_ dt: Double, calm: Bool) -> Bool {
        lift.step(dt, stiffness: 240, ratio: calm ? 1 : 0.6)
        hover.step(dt, stiffness: 260, ratio: calm ? 1 : 0.78)
        // Sinks fast and dead-beat under the finger, comes back with a little overshoot.
        if press.target > 0.5 {
            press.step(dt, stiffness: 1400, ratio: 1)
        } else {
            press.step(dt, stiffness: 420, ratio: calm ? 1 : 0.48)
        }
        open.step(dt, stiffness: 300, ratio: 0.85)
        return ![lift, hover, press, open].allSatisfy(\.isSettled)
    }
}

/// Scroll position, detents, springs and haptics for one shelf stage. The canvas redraws
/// whenever `frameCount` changes; a display link runs only while something is moving.
@MainActor
@Observable
final class ShelfStageModel {
    struct Item: Equatable {
        let id: String
        let title: String
        /// Asset name of the recording's cover, when the song has one.
        var cover: String?
    }

    private(set) var frameCount = 0
    /// The case nearest the centre detent.
    private(set) var focusIndex = 0

    @ObservationIgnored var onSelect: (String) -> Void = { _ in }
    @ObservationIgnored var onOpen: (String) -> Void = { _ in }
    @ObservationIgnored var reduceMotion = false
    /// Which way is up, for mapping device tilt onto the stage.
    @ObservationIgnored var orientation = UIInterfaceOrientation.portrait

    @ObservationIgnored private(set) var items: [Item] = []
    @ObservationIgnored private(set) var selectedID: String?
    @ObservationIgnored private(set) var layout = ShelfLayout(size: .zero)
    /// Centre of the fan in case indices; fractional while moving, beyond the ends while rubber-banding.
    @ObservationIgnored private(set) var position = 0.0
    /// Stage opacity; dips when the row is replaced or, under Reduce Motion, when it jumps.
    @ObservationIgnored private(set) var fade = 1.0

    @ObservationIgnored private var velocity = 0.0
    @ObservationIgnored private var target: Double?
    @ObservationIgnored private var followingPan = false
    @ObservationIgnored private var dragBase: Double?
    @ObservationIgnored private var dragSpeed = 0.0
    @ObservationIgnored private var dragStamp = 0.0
    @ObservationIgnored private var detent = 0
    @ObservationIgnored private var lastTick = 0.0
    @ObservationIgnored private var dynamics: [String: CaseDynamics] = [:]
    @ObservationIgnored private var pressedID: String?
    @ObservationIgnored private var pressStart = CGPoint.zero
    @ObservationIgnored private var pressCaughtMotion = false
    @ObservationIgnored private var hoveredID: String?
    @ObservationIgnored private var openingID: String?
    @ObservationIgnored private var openTask: Task<Void, Never>?
    @ObservationIgnored private var tilt = CGPoint.zero
    @ObservationIgnored private var tiltTarget = CGPoint.zero
    @ObservationIgnored private var isActive = false
    @ObservationIgnored private var link: CADisplayLink?
    @ObservationIgnored private var lastFrame: CFTimeInterval?

    private var lastIndex: Int { max(0, items.count - 1) }

    // MARK: Inputs from the view

    func setSize(_ size: CGSize, topInset: CGFloat) {
        guard size != layout.size || topInset != layout.topInset else { return }
        layout = ShelfLayout(size: size, topInset: topInset)
        redraw()
    }

    /// Adopts the row and the selection. A changed row is replaced in place; a changed
    /// selection on the same row scrolls to it.
    func sync(items newItems: [Item], selectedID newSelection: String?, animated: Bool, quiet: Bool = false) {
        let sameRow = newItems.map(\.id) == items.map(\.id)
        let previous = selectedID
        items = newItems
        selectedID = newSelection
        let known = Set(newItems.map(\.id))
        dynamics = dynamics.filter { known.contains($0.key) }
        retargetLifts(animated: animated)
        let selectedIndex = newSelection.flatMap { id in newItems.firstIndex { $0.id == id } }
        if !sameRow {
            followingPan = false
            dragBase = nil
            jump(to: selectedIndex ?? min(detent, lastIndex), fading: animated)
        } else if newSelection != previous, let selectedIndex {
            // `quiet`: the screen is still arriving, so go straight there without ticks.
            scroll(to: selectedIndex, animated: animated && !quiet)
        }
        redraw()
    }

    /// Runs the display link and tilt updates only while the stage is on screen.
    func setActive(_ active: Bool) {
        guard active != isActive else { return }
        isActive = active
        if active {
            if !reduceMotion {
                ShelfMotion.shared.add(self) { [weak self] gravity in self?.tiltChanged(gravity) }
            }
            wake()
        } else {
            ShelfMotion.shared.remove(self)
            for id in dynamics.keys {
                dynamics[id]?.open = ShelfSpring()
                dynamics[id]?.press = ShelfSpring()
                dynamics[id]?.hover = ShelfSpring()
                dynamics[id]?.lift.snap()
            }
            pressedID = nil
            hoveredID = nil
            link?.invalidate()
            link = nil
            lastFrame = nil
            tiltTarget = .zero
        }
    }

    // MARK: Scrolling

    func scroll(to index: Int, animated: Bool = true) {
        followingPan = false
        let index = min(max(0, index), lastIndex)
        guard animated, layout.size.width > 0, isActive else {
            jump(to: index, fading: false)
            return
        }
        if reduceMotion {
            if index != detent { tick(speed: 4) }
            jump(to: index, fading: true)
            return
        }
        target = Double(index)
        wake()
    }

    /// Moves the centre by whole cases (keyboard arrows, VoiceOver).
    func step(by delta: Int) {
        let index = min(max(0, Int((target ?? position).rounded()) + delta), lastIndex)
        guard items.indices.contains(index) else { return }
        focusIndex = index
        select(items[index].id)
    }

    private func jump(to index: Int, fading: Bool) {
        position = Double(index)
        velocity = 0
        target = nil
        detent = index
        if focusIndex != index { focusIndex = index }
        if fading, isActive {
            fade = 0
            wake()
        }
        redraw()
    }

    private func settle() {
        guard dragBase == nil, target == nil else { return }
        let nearest = min(max(0, position.rounded()), Double(lastIndex))
        guard abs(nearest - position) > 0.0005 else { return }
        target = nearest
        wake()
    }

    /// iOS-style rubber band past either end of the row.
    private func rubberBanded(_ raw: Double) -> Double {
        func band(_ excess: Double) -> Double { excess * 1.4 * 0.55 / (1.4 + 0.55 * excess) }
        if raw < 0 { return -band(-raw) }
        let last = Double(lastIndex)
        return raw > last ? last + band(raw - last) : raw
    }

    /// One click as the centre passes from one case to the next, harder the faster it goes.
    private func crossDetents(speed: Double) {
        guard abs(position - Double(detent)) > 0.53 else { return }
        let nearest = Int(min(max(0, position.rounded()), Double(lastIndex)))
        guard nearest != detent else { return }
        detent = nearest
        focusIndex = nearest
        if followingPan { selectCenteredCase() }
        tick(speed: speed)
    }

    /// Changes the lifted case without interrupting the finger or its coasting spring.
    private func selectCenteredCase() {
        guard items.indices.contains(detent), selectedID != items[detent].id else { return }
        selectedID = items[detent].id
        retargetLifts(animated: true)
        onSelect(items[detent].id)
    }

    private func tick(speed: Double) {
        let now = CACurrentMediaTime()
        guard now - lastTick > 1.0 / 50 else { return }
        lastTick = now
        Haptics.shared.stepTick(intensity: min(1, 0.2 + speed / 14))
    }

    // MARK: Touch

    func touchDown(at point: CGPoint) {
        pressStart = point
        pressCaughtMotion = target != nil && abs(velocity) > 1.2
        if target != nil {
            target = nil
            velocity = 0
        }
        if let hit = hitTest(point) {
            pressedID = hit.id
            var state = dynamics[hit.id] ?? CaseDynamics()
            state.press.target = 1
            state.pressPoint = hit.point
            dynamics[hit.id] = state
        }
        wake()
    }

    func touchMoved(to point: CGPoint) {
        guard let id = pressedID else { return }
        if hypot(point.x - pressStart.x, point.y - pressStart.y) > 10 {
            releasePress()
        } else if let hit = hitTest(point), hit.id == id {
            dynamics[id]?.pressPoint = hit.point
            redraw()
        }
    }

    func touchUp(at point: CGPoint, cancelled: Bool) {
        let id = pressedID
        releasePress()
        guard !cancelled, let id, !pressCaughtMotion, hitTest(point)?.id == id else {
            settle()
            return
        }
        if id == selectedID {
            Haptics.shared.toggle()
            open(id)
        } else {
            Haptics.shared.select()
            select(id)
        }
    }

    private func releasePress() {
        guard let id = pressedID else { return }
        pressedID = nil
        dynamics[id]?.press.target = 0
        wake()
    }

    func panBegan() {
        followingPan = true
        selectCenteredCase()
        releasePress()
        target = nil
        velocity = 0
        dragBase = position
        dragSpeed = 0
        dragStamp = CACurrentMediaTime()
        wake()
    }

    func panChanged(translation: CGFloat) {
        guard let dragBase, layout.stepPoints > 0 else { return }
        let next = rubberBanded(dragBase - Double(translation / layout.stepPoints))
        let now = CACurrentMediaTime()
        if now > dragStamp {
            dragSpeed = 0.5 * dragSpeed + 0.5 * abs(next - position) / (now - dragStamp)
        }
        dragStamp = now
        position = next
        crossDetents(speed: dragSpeed)
        redraw()
    }

    /// `velocity` is the finger's horizontal speed in points per second.
    func panEnded(velocity pointsPerSecond: CGFloat) {
        guard dragBase != nil else { return }
        dragBase = nil
        guard layout.stepPoints > 0 else { return }
        let speed = min(40, max(-40, -Double(pointsPerSecond / layout.stepPoints)))
        let coast = position + speed * 0.22
        velocity = speed
        target = min(max(0, coast.rounded()), Double(lastIndex))
        wake()
    }

    func hover(at point: CGPoint?) {
        let id = point.flatMap { hitTest($0)?.id }
        guard id != hoveredID else { return }
        if let old = hoveredID { dynamics[old]?.hover.target = 0 }
        hoveredID = id
        if let id {
            var state = dynamics[id] ?? CaseDynamics()
            state.hover.target = 1
            dynamics[id] = state
        }
        wake()
    }

    // MARK: Selecting and opening

    /// Lifts a case straight away; the owner's binding catches up through `sync`.
    func select(_ id: String) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        selectedID = id
        retargetLifts(animated: true)
        scroll(to: index)
        onSelect(id)
    }

    /// Selects the centred case, or opens it when it is already the selection.
    func activateFocused() {
        guard items.indices.contains(focusIndex) else { return }
        let id = items[focusIndex].id
        if id == selectedID {
            Haptics.shared.toggle()
            open(id)
        } else {
            Haptics.shared.select()
            select(id)
        }
    }

    /// Swings the lid before handing over; a second call while it swings skips the wait.
    func open(_ id: String) {
        if openingID == id {
            finishOpening()
            return
        }
        guard !reduceMotion, isActive, poses().contains(where: { items[$0.index].id == id }) else {
            onOpen(id)
            return
        }
        finishOpening()
        openingID = id
        var state = dynamics[id] ?? CaseDynamics()
        state.open.target = 1
        dynamics[id] = state
        wake()
        openTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(270))
            guard !Task.isCancelled else { return }
            self?.finishOpening()
        }
    }

    private func finishOpening() {
        openTask?.cancel()
        openTask = nil
        guard let id = openingID else { return }
        openingID = nil
        onOpen(id)
        Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(320))
            self?.dynamics[id]?.open.target = 0
            self?.wake()
        }
    }

    private func retargetLifts(animated: Bool) {
        if let selectedID, items.contains(where: { $0.id == selectedID }), dynamics[selectedID] == nil {
            dynamics[selectedID] = CaseDynamics()
        }
        for id in dynamics.keys {
            dynamics[id]?.lift.target = id == selectedID ? 1 : 0
            if !animated || !isActive { dynamics[id]?.lift.snap() }
        }
        if animated { wake() }
    }

    // MARK: Scene

    /// Visible cases, furthest first.
    func poses() -> [CasePose] {
        guard !items.isEmpty, layout.size.width > 0 else { return [] }
        let centre = Int(position.rounded())
        let range = max(0, centre - layout.reach)...min(lastIndex, max(0, centre + layout.reach))
        return range.map(pose).sorted { $0.depth < $1.depth }
    }

    /// A value snapshot of this frame for the canvas.
    func scene() -> ShelfScene {
        let poses = poses()
        return ShelfScene(poses: poses, titles: poses.map { items[$0.index].title },
                          covers: poses.map { pose in
                              items[pose.index].cover.flatMap { ShelfCovers.image(named: $0, full: pose.chosen > 0.3) }
                          }, fade: fade)
    }

    /// The nearest case under `point` and where on its lid the point lands (-1...1).
    func hitTest(_ point: CGPoint) -> (id: String, point: CGPoint)? {
        for pose in poses().reversed() {
            guard let local = pose.hit(point) else { continue }
            let rect = CaseSpec.lidRim
            return (items[pose.index].id, CGPoint(x: (local.x - rect.midX) / (rect.width / 2), y: (local.y - rect.midY) / (rect.height / 2)))
        }
        return nil
    }

    private func pose(_ index: Int) -> CasePose {
        let state = dynamics[items[index].id] ?? CaseDynamics()
        let offset = Double(index) - position
        let lift = state.lift.value, hover = state.hover.value, press = state.press.value, open = state.open.value
        let rise = reduceMotion ? 0 : lift
        let nudge = reduceMotion ? 0 : hover
        let sink = reduceMotion ? 0 : press
        let swing = reduceMotion ? 0 : open

        let yaw = CaseSpec.yaw + (CaseSpec.yawChosen - CaseSpec.yaw) * rise + 0.05 * nudge
            + 0.1 * sink * state.pressPoint.x + 0.035 * tilt.x
        let pitch = CaseSpec.pitch + 0.08 * sink * state.pressPoint.y + 0.025 * tilt.y
        let height = CaseSpec.liftChosen * rise + 0.045 * nudge + 0.05 * swing
        let scale = 1 + 0.045 * rise + 0.012 * nudge - 0.035 * sink + 0.03 * swing
        let station = layout.station(offset)
        let origin = CGPoint(x: layout.origin.x + station * layout.stepX * layout.unit,
                             y: layout.origin.y - (station * layout.stepY + height - 0.02 * sink) * layout.unit)
        let frame = CaseFrame(origin: origin, yaw: yaw, pitch: pitch, roll: CaseSpec.roll, unit: layout.unit * scale)
        let lidAngle = swing * 1.05

        // The band slides across the lid as the case travels, turns or the device tilts, and
        // re-enters from the far side only once it has fully left the pane.
        let travel = -0.3 + 0.62 * offset + 2.3 * (yaw - CaseSpec.yaw) + 1.5 * tilt.x - 0.6 * tilt.y
        let span = 3.8
        var sheen = (travel + span / 2).truncatingRemainder(dividingBy: span)
        if sheen < 0 { sheen += span }

        return CasePose(
            index: index, offset: offset,
            depth: -offset * CaseSpec.depthStep + CaseSpec.depthChosen * lift + 0.25 * hover + 0.3 * open,
            frame: frame,
            lid: frame.hinged(x: CaseSpec.hingeX, z: CaseSpec.hingeZ, angle: lidAngle),
            lidAngle: lidAngle,
            lift: CGFloat(max(0, height)),
            chosen: max(0, min(1, lift)),
            glow: reduceMotion ? max(0, min(1, lift)) : 0,
            dim: min(0.45, max(0, abs(offset) - 0.5) * 0.14) * (1 - 0.8 * min(1, max(0, lift))) * (1 - 0.6 * min(1, max(0, hover))),
            pressed: max(0, min(1, press)),
            sheen: sheen - span / 2,
            sheenStrength: 1 + 0.35 * lift + 0.3 * hover + 0.25 * press)
    }

    // MARK: Frames

    private func redraw() { frameCount &+= 1 }

    private func wake() {
        redraw()
        guard isActive else { return }
        if link == nil {
            let proxy = LinkProxy(model: self)
            let link = CADisplayLink(target: proxy, selector: #selector(LinkProxy.fire))
            link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
            link.add(to: .main, forMode: .common)
            self.link = link
            lastFrame = nil
        } else if link?.isPaused == true {
            lastFrame = nil
            link?.isPaused = false
        }
    }

    fileprivate func advance(_ link: CADisplayLink) {
        let dt = min(1.0 / 30, max(1.0 / 240, link.targetTimestamp - (lastFrame ?? link.timestamp)))
        lastFrame = link.targetTimestamp
        var moving = dragBase != nil

        if let goal = target, dragBase == nil {
            var spring = ShelfSpring(value: position, velocity: velocity, target: goal)
            spring.step(dt, stiffness: 150, ratio: reduceMotion ? 1 : 0.86)
            position = spring.value
            velocity = spring.velocity
            crossDetents(speed: abs(velocity))
            if spring.isSettled {
                position = goal
                if followingPan {
                    detent = Int(goal)
                    focusIndex = detent
                    selectCenteredCase()
                    followingPan = false
                }
                velocity = 0
                target = nil
            } else {
                moving = true
            }
        }

        for id in Array(dynamics.keys) {
            guard var state = dynamics[id] else { continue }
            if state.step(dt, calm: reduceMotion) { moving = true }
            dynamics[id] = state.isIdle ? nil : state
        }

        let ease = 1 - exp(-dt * 9)
        let gap = CGPoint(x: tiltTarget.x - tilt.x, y: tiltTarget.y - tilt.y)
        if abs(gap.x) + abs(gap.y) > 0.003 {
            tilt.x += gap.x * ease
            tilt.y += gap.y * ease
            moving = true
        }

        if fade < 1 {
            fade = min(1, fade + dt / 0.22)
            moving = true
        }

        redraw()
        if !moving { link.isPaused = true }
    }

    private func tiltChanged(_ gravity: CGPoint) {
        let mapped: CGPoint
        switch orientation {
        case .landscapeRight: mapped = CGPoint(x: -gravity.y, y: gravity.x)
        case .landscapeLeft: mapped = CGPoint(x: gravity.y, y: -gravity.x)
        case .portraitUpsideDown: mapped = CGPoint(x: -gravity.x, y: -gravity.y)
        default: mapped = gravity
        }
        guard abs(mapped.x - tiltTarget.x) + abs(mapped.y - tiltTarget.y) > 0.004 else { return }
        tiltTarget = mapped
        if link?.isPaused != false { wake() }
    }

    #if DEBUG
    /// Freezes a state for screenshot runs; see `ShelfDebug`.
    func applyDebugOverrides() {
        if let value = ShelfDebug.double("Position") { position = value; target = nil; velocity = 0; detent = Int(value.rounded()) }
        if let index = ShelfDebug.int("Press"), items.indices.contains(index) {
            var state = dynamics[items[index].id] ?? CaseDynamics()
            state.press.target = 1; state.press.snap()
            state.pressPoint = CGPoint(x: 0.6, y: -0.5)
            dynamics[items[index].id] = state
        }
        if let index = ShelfDebug.int("Hover"), items.indices.contains(index) {
            var state = dynamics[items[index].id] ?? CaseDynamics()
            state.hover.target = 1; state.hover.snap()
            dynamics[items[index].id] = state
        }
        if let amount = ShelfDebug.double("Open"), let id = selectedID {
            var state = dynamics[id] ?? CaseDynamics()
            state.open.target = amount; state.open.snap()
            dynamics[id] = state
        }
        if let x = ShelfDebug.double("Tilt") { tilt = CGPoint(x: x, y: x * 0.5); tiltTarget = tilt }
        redraw()
    }
    #endif
}

/// What the canvas draws for one frame.
struct ShelfScene {
    var poses: [CasePose] = []
    var titles: [String] = []
    var covers: [Image?] = []
    var fade = 1.0
}

/// Keeps the display link from retaining the model.
private final class LinkProxy: NSObject {
    weak var model: ShelfStageModel?

    init(model: ShelfStageModel) { self.model = model }

    @objc func fire(_ link: CADisplayLink) {
        MainActor.assumeIsolated {
            if let model { model.advance(link) } else { link.invalidate() }
        }
    }
}

/// Cover images for the discs: one full-resolution image for the chosen case, small
/// thumbnails for the rest of the row.
@MainActor
enum ShelfCovers {
    private static let thumbnailSide: CGFloat = 320
    private static var thumbnails: [String: Image] = [:]
    private static var full: (name: String, image: Image)?

    static func image(named name: String, full wantsFull: Bool) -> Image? {
        if wantsFull {
            if let full, full.name == name { return full.image }
            guard let source = UIImage(named: name) else { return nil }
            let image = Image(uiImage: source).interpolation(.high)
            full = (name, image)
            return image
        }
        if let cached = thumbnails[name] { return cached }
        guard let source = UIImage(named: name) else { return nil }
        let small = source.preparingThumbnail(of: CGSize(width: thumbnailSide, height: thumbnailSide)) ?? source
        let image = Image(uiImage: small).interpolation(.high)
        thumbnails[name] = image
        return image
    }
}
