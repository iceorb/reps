import SwiftUI
import UIKit

/// Daily-minutes heatmap with rolling and yearly ranges and a day detail (web `.jr-heatmap`).
/// Tap a day to pick it; press and drag to scrub with a tick per day and a glass callout.
struct HeatmapCard: View {
    let sessions: [PracticeSession]
    @Binding var picked: LocalDay?
    var onLogDay: (LocalDay) -> Void

    @State private var period: HeatmapPeriod?
    @State private var scrub: LocalDay?
    @State private var pulse: HeatmapPulse?
    @State private var cache = HeatmapCache()
    @State private var viewport: CGFloat = 0
    @State private var scroll = ScrollPosition(x: 0)
    @State private var gridFrame = CGRect.zero
    @State private var cardWidth: CGFloat = 0
    @State private var calloutSize = CGSize.zero
    @ScaledMetric(relativeTo: .caption) private var monthRow: CGFloat = 20
    @ScaledMetric(relativeTo: .caption) private var weekdayColumn: CGFloat = 28
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let space = "reps.heatmap"
    private static let legend = ["0", "<5", "5–9", "10–29", "30+"]
    private static let legendSwatch: CGFloat = 10
    private static let calloutGap: CGFloat = 10

    private var activePeriod: HeatmapPeriod {
        period ?? .rollingWeeks(12)
    }

    private func currentModel() -> HeatmapModel { cache.model(sessions: sessions, period: activePeriod) }

    var body: some View {
        let model = currentModel()
        let geometry = HeatmapGeometry.fitting(width: viewport, weekCount: model.weeks.count)
        let day = scrub ?? model.day(preferring: picked)
        Card {
            SectionHeader(title: "Practice calendar") { periodMenu(model) }
            plot(model, geometry, day: day)
            legend
            Divider().overlay(Theme.border)
            if let day { detail(model, day: day) }
        }
        .coordinateSpace(.named(Self.space))
        .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { cardWidth = $0 }
        .overlay(alignment: .topLeading) { callout(model, geometry) }
        .onChange(of: model.totals) { old, new in dayTotalsChanged(from: old, to: new) }
        .onChange(of: ScrollKey(period: model.period, viewport: viewport, cell: geometry.cell), initial: true) {
            showSelectedWeek(model, geometry)
        }
        .onChange(of: picked) { _, day in
            let target = day ?? model.today
            if model.slots[target] == nil {
                period = day == nil ? .rollingWeeks(12) : .year(target.year)
            }
        }
        #if DEBUG
        .onAppear {
            if DebugLaunch.string("RepsHeatmapPeriod") == "year" { period = .year(LocalDay(Date()).year) }
            if DebugLaunch.string("RepsHeatmapPeriod") == "13w" { period = .rollingWeeks(12) }
            if let back = DebugLaunch.int("RepsHeatmapScrub") { scrub = LocalDay(Date()).adding(days: -back) }
        }
        #endif
    }

    // MARK: Header

    private func periodMenu(_ model: HeatmapModel) -> some View {
        Menu {
            Picker("Heatmap date range", selection: Binding(get: { model.period }, set: { choose($0) })) {
                ForEach(PracticeStats.heatmapPeriods(sessions)) { Text($0.title).tag($0) }
            }
        } label: {
            MenuPill(title: model.period.title)
        }
        .accessibilityLabel("Heatmap date range")
        .accessibilityValue(model.period.title)
    }

    private func choose(_ next: HeatmapPeriod) {
        guard next != activePeriod else { return }
        Haptics.shared.select()
        withAnimation(Theme.Motion.reduced(Theme.Motion.reflow, reduce: reduceMotion)) {
            let nextModel = cache.model(sessions: sessions, period: next)
            period = next
            if nextModel.slots[picked ?? nextModel.today] == nil {
                picked = nextModel.slots[nextModel.today] != nil ? nil
                    : nextModel.totals.keys.filter { nextModel.slots[$0] != nil }.max() ?? nextModel.slots.keys.max()
            }
        }
    }

    // MARK: Plot

    private func plot(_ model: HeatmapModel, _ geometry: HeatmapGeometry, day: LocalDay?) -> some View {
        HStack(alignment: .top, spacing: geometry.gap) {
            weekdayLabels(geometry)
                .padding(.top, monthRow + HeatmapGeometry.overflow)
            ScrollView(.horizontal) {
                VStack(alignment: .leading, spacing: 0) {
                    monthLabels(model, geometry)
                    HeatmapGrid(model: model, geometry: geometry, selected: day, isScrubbing: scrub != nil, pulse: pulse)
                        .id(model.period)
                        .onGeometryChange(for: CGRect.self, of: { $0.frame(in: .named(Self.space)) }) { gridFrame = $0 }
                        .contentShape(Rectangle())
                        .onTapGesture { tapped(at: $0) }
                        .gesture(ScrubGesture(onChange: { scrubbed(to: $0) }, onEnd: { scrubEnded() }))
                }
                .padding(.vertical, HeatmapGeometry.overflow)
            }
            .scrollIndicators(.hidden)
            .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
            .scrollPosition($scroll)
            .scrollClipDisabled()
            .mask(Rectangle().padding(.vertical, -HeatmapGeometry.overflow))
            .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { viewport = $0 }
        }
        .padding(.vertical, -HeatmapGeometry.overflow)
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .focusable()
        .onKeyPress(keys: [.leftArrow, .rightArrow, .upArrow, .downArrow]) { press in
            switch press.key {
            case .leftArrow: step(-7)
            case .rightArrow: step(7)
            case .upArrow: step(-1)
            default: step(1)
            }
            return .handled
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Daily practice time, \(model.period.title)")
        .accessibilityValue(day.map { spokenSummary(model, $0) } ?? "")
        .accessibilityHint("Swipe up or down to move a day at a time")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: step(1)
            case .decrement: step(-1)
            @unknown default: break
            }
        }
        .accessibilityAction(named: "Next week") { step(7) }
        .accessibilityAction(named: "Previous week") { step(-7) }
        .accessibilityAction(named: "Log this day") { if let day { onLogDay(day) } }
    }

    private func weekdayLabels(_ geometry: HeatmapGeometry) -> some View {
        let symbols = Calendar.current.shortWeekdaySymbols
        return VStack(alignment: .leading, spacing: geometry.gap) {
            ForEach(0..<7, id: \.self) { row in
                Text(row.isMultiple(of: 2) ? symbols[(row + 1) % 7] : " ")
                    .repsText(.caption)
                    .foregroundStyle(Theme.muted)
                    .fixedSize()
                    .frame(width: weekdayColumn, height: geometry.cell, alignment: .leading)
            }
        }
    }

    private func monthLabels(_ model: HeatmapModel, _ geometry: HeatmapGeometry) -> some View {
        ZStack(alignment: .topLeading) {
            ForEach(model.weeks.filter { $0.monthLabel != nil }) { week in
                Text(week.monthLabel ?? "")
                    .repsText(.caption)
                    .foregroundStyle(Theme.muted)
                    .fixedSize()
                    .offset(x: CGFloat(week.index) * geometry.pitch)
            }
        }
        .frame(width: geometry.width, height: monthRow, alignment: .topLeading)
    }

    private var legend: some View {
        let title = Text("Daily minutes").repsText(.caption).foregroundStyle(Theme.muted)
        let keys = HStack(spacing: Theme.Spacing.s + 1) {
            ForEach(Array(Self.legend.enumerated()), id: \.offset) { level, label in key(level, label) }
        }
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: Theme.Spacing.m - 2) {
                Spacer(minLength: 0)
                title
                keys
            }
            VStack(alignment: .leading, spacing: Theme.Spacing.xs + 2) {
                title
                keys
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            // Large type: the keys wrap. A row that could not shrink would widen the whole screen.
            VStack(alignment: .leading, spacing: Theme.Spacing.xs + 2) {
                title
                FlowLayout(spacing: Theme.Spacing.s + 1, lineSpacing: Theme.Spacing.xs) {
                    ForEach(Array(Self.legend.enumerated()), id: \.offset) { level, label in key(level, label) }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Legend, daily minutes from dark to bright: none, under 5, 5 to 9, 10 to 29, 30 or more")
    }

    private func key(_ level: Int, _ label: String) -> some View {
        HStack(spacing: Theme.Spacing.xs) {
            RoundedRectangle(cornerRadius: 2, style: .continuous)
                .fill(Theme.heat[level])
                .frame(width: Self.legendSwatch, height: Self.legendSwatch)
            Text(label).repsText(.caption).foregroundStyle(Theme.muted).fixedSize()
        }
    }

    // MARK: Day detail

    private func detail(_ model: HeatmapModel, day: LocalDay) -> some View {
        let list = cache.sessions(on: day)
        let seconds = model.totals[day] ?? 0
        let title = Text(day.date(), format: .dateTime.weekday(.abbreviated).month(.abbreviated).day().year())
            .repsText(.bodyStrong)
            .foregroundStyle(Theme.ink)
        let summary = Text("\(PracticeStats.formatDuration(seconds)) · \(list.count) \(list.count == 1 ? "session" : "sessions")")
            .repsText(.callout)
            .foregroundStyle(Theme.muted)
            .contentTransition(reduceMotion ? .opacity : .numericText())
        let log = Button("Log this day") { onLogDay(day) }
            .buttonStyle(.repsBare)
            .repsText(.callout)
            .foregroundStyle(Theme.inkBright)
            .frame(minHeight: Theme.Size.minTouch)
            .contentShape(Rectangle())
            .padding(.vertical, -Theme.Spacing.m)
        return VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.m - 1) {
                    title
                    summary
                    Spacer(minLength: Theme.Spacing.s)
                    log
                }
                VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                    HStack(alignment: .firstTextBaseline) {
                        title
                        Spacer(minLength: Theme.Spacing.s)
                        log
                    }
                    summary
                }
            }
            .accessibilityElement(children: .contain)
            if scrub == nil {
                ForEach(list) { session in
                    Text("\(session.songTitle) · \(PracticeStats.formatDuration(session.seconds))")
                        .repsText(.callout)
                        .foregroundStyle(Theme.muted)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .transition(.opacity.combined(with: .offset(y: -4)))
                }
            }
        }
        .animation(Theme.Motion.reduced(Theme.Motion.track, reduce: reduceMotion), value: day)
    }

    private func spokenSummary(_ model: HeatmapModel, _ day: LocalDay) -> String {
        let count = cache.sessions(on: day).count
        let date = day.date().formatted(.dateTime.weekday(.wide).month(.wide).day().year())
        return "\(date), \(PracticeStats.formatDuration(model.totals[day] ?? 0)), \(count) \(count == 1 ? "session" : "sessions")"
    }

    // MARK: Callout

    @ViewBuilder
    private func callout(_ model: HeatmapModel, _ geometry: HeatmapGeometry) -> some View {
        ZStack(alignment: .topLeading) {
            if let scrub, let slot = model.slots[scrub] {
                let count = cache.sessions(on: scrub).count
                let centre = geometry.center(slot)
                let half = calloutSize.width / 2 + Theme.Spacing.s
                let x = min(max(gridFrame.minX + centre.x, half), max(half, cardWidth - half))
                let y = gridFrame.minY + centre.y - geometry.pitch - Self.calloutGap - calloutSize.height / 2
                let date = Text(scrub.date(), format: .dateTime.weekday(.abbreviated).month(.abbreviated).day())
                    .foregroundStyle(Theme.inkBright)
                Text("\(date) · \(PracticeStats.formatDuration(model.totals[scrub] ?? 0)) · \(count) \(count == 1 ? "session" : "sessions")")
                    .foregroundStyle(Theme.ink)
                    .repsText(.callout)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .frame(maxWidth: max(0, cardWidth - 4 * Theme.Spacing.l))
                    .fixedSize()
                    .contentTransition(reduceMotion ? .opacity : .numericText())
                    .padding(.horizontal, Theme.Spacing.m + 2)
                    .padding(.vertical, Theme.Spacing.s)
                    .glassEffect(.regular, in: Capsule())
                    .onGeometryChange(for: CGSize.self, of: { $0.size }) { calloutSize = $0 }
                    .position(x: x, y: y)
                    .transition(reduceMotion ? .opacity : .scale(scale: 0.7, anchor: .bottom).combined(with: .opacity))
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    // MARK: Picking and scrubbing

    private func tapped(at point: CGPoint) {
        let model = currentModel()
        let geometry = HeatmapGeometry.fitting(width: viewport, weekCount: model.weeks.count)
        guard let day = model.nearestDay(to: geometry.slot(at: point)), day != picked else { return }
        Haptics.shared.select()
        withAnimation(Theme.Motion.reduced(Theme.Motion.land, reduce: reduceMotion)) { picked = day }
    }

    private func scrubbed(to point: CGPoint) {
        let model = currentModel()
        let geometry = HeatmapGeometry.fitting(width: viewport, weekCount: model.weeks.count)
        guard let day = model.nearestDay(to: geometry.slot(at: point)), day != scrub else { return }
        if let previous = scrub {
            tick(from: previous, to: day, model: model)
        } else {
            Haptics.shared.select()
        }
        withAnimation(Theme.Motion.reduced(Theme.Motion.track, reduce: reduceMotion)) { scrub = day }
    }

    private func scrubEnded() {
        guard let day = scrub else { return }
        withAnimation(Theme.Motion.reduced(Theme.Motion.reflow, reduce: reduceMotion)) {
            picked = day
            scrub = nil
        }
    }

    /// One tick per day; firmer on busier days and when the finger crosses into a week with practice.
    private func tick(from previous: LocalDay, to day: LocalDay, model: HeatmapModel) {
        guard let slot = model.slots[day] else { return }
        var intensity = 0.3 + 0.12 * Double(PracticeStats.heatLevel(model.totals[day] ?? 0))
        if model.slots[previous]?.week != slot.week, model.weekHasPractice[slot.week] { intensity = max(intensity, 0.85) }
        Haptics.shared.stepTick(intensity: intensity)
    }

    private func step(_ days: Int) {
        let model = currentModel()
        guard let current = model.day(preferring: picked) else { return }
        let target = current.adding(days: days)
        guard model.slots[target] != nil else { return }
        tick(from: current, to: target, model: model)
        withAnimation(Theme.Motion.reduced(Theme.Motion.land, reduce: reduceMotion)) {
            picked = target
            let geometry = HeatmapGeometry.fitting(width: viewport, weekCount: model.weeks.count)
            if geometry.width > viewport, let slot = model.slots[target] {
                let x = CGFloat(slot.week) * geometry.pitch
                scroll.scrollTo(x: min(geometry.width - viewport, max(0, x - viewport / 2)))
            }
        }
    }

    // MARK: Reactions

    private func dayTotalsChanged(from old: [LocalDay: Int], to new: [LocalDay: Int]) {
        // A running timer regularly refreshes totals. Keep the day the reader selected.
        if let added = new.keys.filter({ old[$0] == nil }).max() {
            pulse = HeatmapPulse(day: added)
        }
    }

    /// Opens a scrolling year on the current week rather than on January.
    private func showSelectedWeek(_ model: HeatmapModel, _ geometry: HeatmapGeometry) {
        guard viewport > 0 else { return }
        let overflow = geometry.width - viewport
        guard overflow > 0 else {
            scroll.scrollTo(x: 0)
            return
        }
        let week = model.slots[picked ?? model.today]?.week ?? model.weeks.count - 1
        scroll.scrollTo(x: min(overflow, max(0, CGFloat(week + 3) * geometry.pitch - viewport)))
    }
}

private struct ScrollKey: Equatable {
    var period: HeatmapPeriod
    var viewport: CGFloat
    var cell: CGFloat
}

struct HeatmapPulse: Equatable {
    var day: LocalDay
    var token = UUID()
}

// MARK: - Grid

private struct HeatmapGrid: View {
    let model: HeatmapModel
    let geometry: HeatmapGeometry
    let selected: LocalDay?
    let isScrubbing: Bool
    let pulse: HeatmapPulse?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let ring: CGFloat = 2
    private static let liftScale: CGFloat = 1.55

    var body: some View {
        HeatmapCells(model: model, geometry: geometry)
            .equatable()
            .overlay(alignment: .topLeading) { cursor }
            .overlay(alignment: .topLeading) { pulseRing }
    }

    @ViewBuilder
    private var cursor: some View {
        if let selected, let slot = model.slots[selected], let cell = model.cell(at: slot) {
            let lifted = isScrubbing && !reduceMotion
            let outline = geometry.cell + 2 * Self.ring
            ZStack {
                RoundedRectangle(cornerRadius: geometry.radius, style: .continuous)
                    .fill(Theme.heat[cell.level])
                    .frame(width: geometry.cell, height: geometry.cell)
                    .opacity(isScrubbing ? 1 : 0)
                RoundedRectangle(cornerRadius: geometry.radius + Self.ring, style: .continuous)
                    .strokeBorder(Theme.inkBright, lineWidth: Self.ring)
                    .frame(width: outline, height: outline)
            }
            .scaleEffect(lifted ? Self.liftScale : 1)
            .position(geometry.center(slot))
            .allowsHitTesting(false)
        }
    }

    @ViewBuilder
    private var pulseRing: some View {
        if let pulse, let slot = model.slots[pulse.day] {
            PulseRing(size: geometry.cell, radius: geometry.radius)
                .id(pulse.token)
                .position(geometry.center(slot))
                .allowsHitTesting(false)
        }
    }
}

/// The day cells. Equatable so moving the cursor does not re-diff a year of cells.
private struct HeatmapCells: View, Equatable {
    let model: HeatmapModel
    let geometry: HeatmapGeometry
    @State private var appeared = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let staggerSpan: TimeInterval = 0.45
    private static let maxStep: TimeInterval = 0.018

    nonisolated static func == (lhs: HeatmapCells, rhs: HeatmapCells) -> Bool {
        lhs.model == rhs.model && lhs.geometry == rhs.geometry
    }

    var body: some View {
        let step = min(Self.maxStep, Self.staggerSpan / Double(model.weeks.count + 6))
        HStack(alignment: .top, spacing: geometry.gap) {
            ForEach(model.weeks) { week in
                VStack(spacing: geometry.gap) {
                    ForEach(0..<7, id: \.self) { row in
                        cell(week.days[row], delay: Double(week.index + row) * step)
                    }
                }
            }
        }
        .onAppear { appeared = true }
    }

    @ViewBuilder
    private func cell(_ cell: HeatmapCell?, delay: TimeInterval) -> some View {
        if let cell {
            let shape = RoundedRectangle(cornerRadius: geometry.radius, style: .continuous)
            shape.fill(Theme.heat[cell.level])
                .overlay {
                    if cell.isToday {
                        Circle().fill(cell.level >= 3 ? Theme.onPrimary : Theme.inkBright).padding(geometry.cell * 0.3)
                    }
                }
                .frame(width: geometry.cell, height: geometry.cell)
                .opacity(cell.isFuture ? 0.23 : 1)
                .animation(Theme.Motion.fade, value: cell.level)
                .scaleEffect(appeared || reduceMotion ? 1 : 0.3)
                .opacity(appeared ? 1 : 0)
                .animation(reduceMotion ? Theme.Motion.fade : Theme.Motion.land.delay(delay), value: appeared)
        } else {
            Color.clear.frame(width: geometry.cell, height: geometry.cell)
        }
    }
}

/// A bright flash and an expanding ring on the day a session just landed on.
private struct PulseRing: View {
    let size: CGFloat
    let radius: CGFloat
    @State private var fired = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        ZStack {
            shape.fill(Theme.inkBright).opacity(fired ? 0 : 0.9)
            shape.strokeBorder(Theme.inkBright, lineWidth: Theme.Stroke.focus)
                .scaleEffect(fired && !reduceMotion ? 3 : 1)
                .opacity(fired ? 0 : 1)
        }
        .frame(width: size, height: size)
        .onAppear {
            withAnimation(.easeOut(duration: 0.85)) { fired = true }
        }
    }
}

// MARK: - Scrub gesture

/// Press-and-drag. A UIKit long press, so it waits out a scroll instead of blocking it and then
/// owns the touch once it begins.
private struct ScrubGesture: UIGestureRecognizerRepresentable {
    var onChange: (CGPoint) -> Void
    var onEnd: () -> Void

    func makeUIGestureRecognizer(context: Context) -> UILongPressGestureRecognizer {
        let recognizer = UILongPressGestureRecognizer()
        recognizer.minimumPressDuration = 0.16
        return recognizer
    }

    func handleUIGestureRecognizerAction(_ recognizer: UILongPressGestureRecognizer, context: Context) {
        switch recognizer.state {
        case .began, .changed: onChange(context.converter.localLocation)
        case .ended, .cancelled, .failed: onEnd()
        default: break
        }
    }
}
