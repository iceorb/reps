import Foundation
import Testing
@testable import Reps

@MainActor
struct LaunchCurtainTests {
    @Test func onlyTheFirstWindowShowsItAndOnlyOnce() {
        let curtain = LaunchCurtain()
        let first = UUID(), second = UUID()
        #expect(curtain.isUp(for: first) && curtain.isUp(for: second))
        curtain.claim(first)
        curtain.claim(second)
        #expect(curtain.isUp(for: first) && !curtain.isUp(for: second))
        curtain.drop()
        #expect(!curtain.isUp(for: first) && !curtain.isUp(for: UUID()))
    }
}

struct LaunchScoreTests {
    private let samples = stride(from: 0.0, through: 1, by: 0.01)

    @Test func pulledStringIsPinnedAtBothEndsAndPeaksNearThePluck() {
        #expect(abs(LaunchScore.displacement(at: 0, pull: 1, ring: 0)) < 1e-9)
        #expect(abs(LaunchScore.displacement(at: 1, pull: 1, ring: 0)) < 1e-9)
        let peak = samples.max { LaunchScore.displacement(at: $0, pull: 1, ring: 0) < LaunchScore.displacement(at: $1, pull: 1, ring: 0) }!
        #expect(abs(peak - LaunchScore.pluckPoint) < 0.1)
        #expect(abs(LaunchScore.displacement(at: peak, pull: 1, ring: 0) - 1) < 0.01)
    }

    @Test func releaseStartsFromThePulledShapeAndRingsDown() {
        func reach(_ ring: Double) -> Double { samples.map { abs(LaunchScore.displacement(at: $0, pull: 1, ring: ring)) }.max()! }
        for u in samples {
            #expect(abs(LaunchScore.displacement(at: u, pull: 1, ring: 1e-6) - LaunchScore.displacement(at: u, pull: 1, ring: 0)) < 1e-3)
        }
        #expect(reach(0.4) < 0.3)
        #expect(reach(LaunchScore.liftStart - LaunchScore.pluck) < 0.06)
    }

    @Test func stagesRunInOrderAndEndClear() {
        #expect(LaunchScore.frame(at: 0).stage == .opening)
        #expect(LaunchScore.frame(at: 0).stringOpacity == 0)
        #expect(LaunchScore.frame(at: LaunchScore.pluck + 0.01).stage == .ringing)
        let settled = LaunchScore.frame(at: LaunchScore.liftStart - 0.01)
        #expect(settled.stage == .ringing && settled.lift == 0 && settled.spread == 0)
        #expect(settled.letters.allSatisfy { $0 == 1 })
        #expect(LaunchScore.frame(at: LaunchScore.liftStart + 0.1).stage == .lifting)
        let end = LaunchScore.frame(at: LaunchScore.total(reduced: false) + 0.001)
        #expect(end.stage == .done && end.lift == 1)
    }

    @Test func tapSkipsStraightToTheLift() {
        let skipped = LaunchScore.frame(at: 0.3, liftStart: 0.2)
        #expect(skipped.stage == .lifting && skipped.lift > 0)
        #expect(LaunchScore.frame(at: 0.201 + LaunchScore.liftDuration, liftStart: 0.2).stage == .done)
        // A tap during the lift must not restart it.
        #expect(LaunchScore.frame(at: 1.5, liftStart: 1.45).lift == LaunchScore.frame(at: 1.5).lift)
    }

    @Test func reducedPathNeverMovesTheString() {
        let total = LaunchScore.total(reduced: true)
        for time in stride(from: 0.0, through: total, by: 0.05) {
            let frame = LaunchScore.frame(at: time, reduced: true)
            #expect(frame.pull == 0 && frame.ring == 0 && frame.spread == 0 && frame.stage != .ringing)
        }
        #expect(LaunchScore.frame(at: total + 0.001, reduced: true).stage == .done)
    }
}
