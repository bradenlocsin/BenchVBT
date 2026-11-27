import Foundation
import Testing
@testable import VBTCore

/// Real recordings from the watch (debug dumps), with the lifter's own rep counts.
/// Each includes the walk-up, lying down, unrack, re-rack and sitting up.
@Suite("Real recordings")
struct RealDataTests {
    private func load(_ name: String) throws -> [MotionSample] {
        let url = try #require(Bundle.module.url(forResource: name, withExtension: "csv", subdirectory: "Fixtures"))
        return try DebugTrace.samples(contentsOf: url)
    }

    private func run(_ samples: [MotionSample]) -> (all: [RepResult], live: [RepResult]) {
        let d = RepDetector()
        let live = d.process(samples)
        d.flush()
        return (d.reps, live)
    }

    @Test func emptyBar45x5() throws {
        let (reps, live) = run(try load("real-45x5"))
        #expect(reps.count == 5)
        #expect(live.count == 5, "every rep should be reported at lockout, not at End Set")
        for r in reps {
            #expect((0.35...0.55).contains(r.concentricDisplacement), "ROM \(r.concentricDisplacement)")
            #expect((0.4...1.2).contains(r.meanConcentricVelocity), "MCV \(r.meanConcentricVelocity)")
        }
    }

    @Test func set95x5StartedFromPhone() throws {
        let (reps, live) = run(try load("real-95x5"))
        #expect(reps.count == 5)
        #expect(live.count >= 4)
        for r in reps { #expect((0.38...0.52).contains(r.concentricDisplacement), "ROM \(r.concentricDisplacement)") }
    }

    @Test func set135x5FastPausedSlowThenRerack() throws {
        // 2 fast, 1 paused (~1 s on the chest), 2 slow — the last one a grinder racked at once.
        let (reps, _) = run(try load("real-135x5-paused-slow"))
        try #require(reps.count == 5)
        let mcv = reps.map(\.meanConcentricVelocity)
        #expect(mcv[3] < mcv[0] * 0.6 && mcv[4] < mcv[0] * 0.6, "slow reps should read slow: \(mcv)")
        #expect(reps[2].repDuration > 1.5, "paused rep includes its pause: \(reps[2].repDuration)")
    }

    @Test func set135x9WithSlowReps() throws {
        // 5 normal reps, 3 deliberately slow, 1 fast.
        let (reps, live) = run(try load("real-135x9"))
        try #require(reps.count == 9)
        #expect(live.count >= 8, "only the last rep (immediately re-racked) may wait for End Set")
        let mcv = reps.map(\.meanConcentricVelocity)
        let normal = mcv[0..<4], slow = mcv[5..<8]
        #expect(slow.max()! < normal.min()! * 0.6, "slow reps should read much slower: \(mcv)")
        #expect(mcv[8] > slow.max()! * 1.5, "final fast rep should read fast again: \(mcv)")
        for r in reps { #expect((0.33...0.55).contains(r.concentricDisplacement), "ROM \(r.concentricDisplacement)") }
        // Velocity loss over the set crosses a 20% threshold.
        var tracker = SetVelocityTracker(thresholdPercent: 20)
        #expect(mcv.map { tracker.add(mcv: $0) }.contains { $0.rackIt })
    }
}
