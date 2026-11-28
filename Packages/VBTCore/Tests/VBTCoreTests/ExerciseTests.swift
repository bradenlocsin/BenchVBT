import Foundation
import Testing
@testable import VBTCore

@Suite("Other lifts")
struct ExerciseTests {
    /// Concentric-first rep as seen by the watch: lift `rom` (negative = pull down), hold at
    /// the top, lower back, hold at the bottom.
    static func liftFirstRep(rom: Double, up: Double, down: Double, top: Double = 0.3, bottom: Double = 0.6) -> [TraceBuilder.Piece] {
        [.move(displacement: rom, duration: up), .hold(top), .move(displacement: -rom, duration: down), .hold(bottom)]
    }

    private func run(_ ex: Exercise, _ pieces: [TraceBuilder.Piece], noise: Double = 0.05, seed: UInt64 = 7) -> (live: [RepResult], all: [RepResult]) {
        let samples = TraceBuilder(noiseSD: noise, seed: seed).build(pieces)
        let d = RepDetector(config: ex.detectorConfig)
        let live = d.process(samples)
        _ = d.flush()
        return (live, d.reps)
    }

    @Test(arguments: [Exercise.overheadPress, .deadlift])
    func liftFirstCountsAndMCV(_ ex: Exercise) {
        let rom = 0.5
        let ups = [0.7, 0.8, 0.9, 1.1, 1.4]
        var pieces: [TraceBuilder.Piece] = [.hold(1.5)]
        for u in ups { pieces += Self.liftFirstRep(rom: rom, up: u, down: 0.9) }
        pieces.append(.hold(1.0))
        let r = run(ex, pieces)
        #expect(r.all.count == ups.count)
        #expect(r.live.count >= ups.count - 1)
        for (rep, u) in zip(r.all, ups) {
            let truth = rom / u
            #expect(abs(rep.meanConcentricVelocity - truth) / truth < 0.12, "rep \(rep.index): \(rep.meanConcentricVelocity) vs \(truth)")
        }
    }

    @Test func pulldownCountsDownwardPulls() {
        let rom = 0.5
        let pulls = [0.6, 0.7, 0.8, 0.9, 1.0, 1.2]
        var pieces: [TraceBuilder.Piece] = [.hold(1.5)]
        // Hand moves DOWN on the pull, then back up.
        for u in pulls { pieces += Self.liftFirstRep(rom: -rom, up: u, down: 1.0, top: 0.3, bottom: 0.5) }
        pieces.append(.hold(1.0))
        let r = run(.latPulldown, pieces)
        #expect(r.all.count == pulls.count)
        for (rep, u) in zip(r.all, pulls) {
            let truth = rom / u
            #expect(abs(rep.meanConcentricVelocity - truth) / truth < 0.12)
        }
        // The same trace read as a bench press finds the "presses" on the way back up instead.
        let asBench = run(.benchPress, pieces).all
        #expect(asBench.allSatisfy { abs($0.meanConcentricVelocity - 0.5) < 0.1 })
    }

    @Test func rowCountsShortFastPulls() {
        let rom = 0.35
        let pulls = [0.45, 0.5, 0.55, 0.65, 0.8]
        var pieces: [TraceBuilder.Piece] = [.hold(1.5)]
        for u in pulls { pieces += Self.liftFirstRep(rom: rom, up: u, down: 0.8, top: 0.3, bottom: 0.5) }
        pieces.append(.hold(1.0))
        let r = run(.row, pieces)
        #expect(r.all.count == pulls.count)
        for (rep, u) in zip(r.all, pulls) {
            let truth = rom / u
            #expect(abs(rep.meanConcentricVelocity - truth) / truth < 0.12, "rep \(rep.index): \(rep.meanConcentricVelocity) vs \(truth)")
        }
    }

    @Test func liftFirstIgnoresUnpairedLift() {
        // Standing up after the last deadlift: a big rise with no lowering after it.
        var pieces: [TraceBuilder.Piece] = [.hold(1.5)]
        pieces += Self.liftFirstRep(rom: 0.5, up: 0.8, down: 0.9)
        pieces += Self.liftFirstRep(rom: 0.5, up: 0.9, down: 0.9)
        pieces += [.move(displacement: 0.6, duration: 1.2), .hold(2.5)]
        #expect(run(.deadlift, pieces).all.count == 2)
    }

    @Test func liftFirstLongLockoutHold() {
        // Holding a deadlift lockout for 3 s splits the rep across two segments.
        var pieces: [TraceBuilder.Piece] = [.hold(1.5)]
        pieces += Self.liftFirstRep(rom: 0.5, up: 0.8, down: 0.9, top: 3.0)
        pieces += Self.liftFirstRep(rom: 0.5, up: 1.0, down: 0.9, top: 3.0)
        let r = run(.deadlift, pieces)
        #expect(r.all.count == 2)
        #expect(abs((r.all.first?.meanConcentricVelocity ?? 0) - 0.5 / 0.8) / (0.5 / 0.8) < 0.12)
    }

    @Test func squatCounts() {
        let rom = 0.6
        let ups = [0.9, 1.0, 1.2, 1.5]
        var pieces: [TraceBuilder.Piece] = [.hold(1.5)]
        for u in ups { pieces += TraceBuilder.rep(rom: rom, down: 1.3, up: u, lockout: 0.6) }
        let r = run(.squat, pieces)
        #expect(r.all.count == ups.count)
        for (rep, u) in zip(r.all, ups) {
            #expect(abs(rep.meanConcentricVelocity - rom / u) / (rom / u) < 0.12)
        }
    }

    @Test func recordDecodesExercise() throws {
        let rec = SetRecord(date: .now, weightLb: 100, reps: 8, exercise: .latPulldown)
        let back = try #require(SyncProtocol.decode(SetRecord.self, from: SyncProtocol.encode(rec)!))
        #expect(back.exercise == .latPulldown)
        var dict = try #require(try JSONSerialization.jsonObject(with: SyncProtocol.encode(rec)!) as? [String: Any])
        dict["exercise"] = "zercher"
        let unknown = SyncProtocol.decode(SetRecord.self, from: try JSONSerialization.data(withJSONObject: dict))
        #expect(unknown?.exercise == .benchPress)
    }
}
