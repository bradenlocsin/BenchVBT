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

    @Test func machinePushdownsCountOnlyReturnedPresses() throws {
        let lift = Exercise.tricepsPushdown
        var pieces: [TraceBuilder.Piece] = [.hold(1)]
        for _ in 0..<4 { pieces += Self.liftFirstRep(rom: -0.30, up: 0.6, down: 1) }
        pieces += [.move(displacement: -0.30, duration: 0.6), .hold(1)]
        let result = run(lift, pieces)
        #expect(result.live.count == 4)
        #expect(result.all.count == 4)
        #expect(lift.isBeta && !lift.hasVelocityTargetBuzz && !lift.hasPublishedMVT)
        #expect(Exercise.pickerCases.contains(lift))
        let record = SetRecord(date: .now, weightLb: 50, reps: 4, repMCVs: [0.6, 0.55, 0.5, 0.45], exercise: lift)
        let data = try #require(SyncProtocol.encode(record))
        #expect(SyncProtocol.decode(SetRecord.self, from: data)?.exercise == lift)
        let estimate = try #require(StrengthEstimator(exercise: lift).estimate(for: record, history: []))
        #expect(estimate.sources == [.reps])
    }

    @Test func firstPressAfterRotatingIntoPosition() throws {
        // Reaching for the handles and pressing without a clean segment boundary.
        let pieces: [TraceBuilder.Piece] = [.hold(1), .move(displacement: 0.8, duration: 1), .hold(0.8)]
        let pair = Self.liftFirstRep(rom: 0.45, up: 1, down: 0.8, top: 0, bottom: 0)
        var samples = TraceBuilder().build(pieces + pair + pair + [.hold(1)])
        for i in samples.indices {
            samples[i].gravity = samples[i].t < 1.8 ? Vec3(1, 0, 0) : Vec3(0, 0, -1)
            // Small acceleration offset during the first press merges it with setup
            // when drift correction spans the entire segment.
            if samples[i].t > 2.8, samples[i].t < 4.6 { samples[i].a -= 0.25 }
        }
        let detector = RepDetector(config: Exercise.overheadPress.detectorConfig)
        let live = detector.process(samples)
        detector.flush()
        try #require(detector.reps.count == 2)
        #expect(live.count == 2)
        #expect(detector.reps[0].bottomTime > 2.5)
        #expect(detector.reps[0].topTime < 4)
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

    @Test func tBarRowCountsShortPulls() {
        // T-bar pulls are shorter than a bent-over barbell row: the chest pad or landmine stops them.
        let rom = 0.25
        let pulls = [0.4, 0.45, 0.5, 0.6]
        var pieces: [TraceBuilder.Piece] = [.hold(1.5)]
        for u in pulls { pieces += Self.liftFirstRep(rom: rom, up: u, down: 0.7, top: 0.3, bottom: 0.5) }
        pieces.append(.hold(1.0))
        let r = run(.tBarRow, pieces)
        #expect(r.all.count == pulls.count)
        // Looser than the 0.35 m row: the boundary trim is a bigger share of a short, fast pull
        // (the 0.56 m/s rep reads 0.46). Untuned until there's a real T-bar recording.
        for (rep, u) in zip(r.all, pulls) {
            let truth = rom / u
            #expect(abs(rep.meanConcentricVelocity - truth) / truth < 0.2, "rep \(rep.index): \(rep.meanConcentricVelocity) vs \(truth)")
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

    // MARK: One arm / both arms

    @Test func oneArmCurlIsItsOwnLiftWithTheSameTracking() throws {
        let one = Exercise.curlOneArm
        #expect(one.rawValue == "curl-1arm")
        #expect(Exercise(stored: "curl-1arm") == .curlOneArm)
        #expect(one.arcConfig != nil, "tracked with the gyroscope like two-arm curls")
        #expect(one.defaultMVT == Exercise.curl.defaultMVT)
        #expect(!one.hasPublishedMVT)
        #expect(one.defaultWeightLb < Exercise.curl.defaultWeightLb)
        #expect(one.minWeightLb <= 5)
        #expect(PRProjection.relativeStrengthRange(one).upperBound
                < PRProjection.relativeStrengthRange(.curl).upperBound)
    }

    @Test func armsSwitchMovesBetweenVariants() {
        #expect(Exercise.curl.withOneArm(true) == .curlOneArm)
        #expect(Exercise.curlOneArm.withOneArm(false) == .curl)
        #expect(Exercise.curlOneArm.withOneArm(true) == .curlOneArm)
        #expect(Exercise.curl.withOneArm(false) == .curl)
        #expect(Exercise.curlOneArm.pickerLift == .curl)
        #expect(Exercise.curlOneArm.isOneArm && !Exercise.curl.isOneArm)
        // Lifts without a one-arm version ignore the switch.
        #expect(Exercise.benchPress.withOneArm(true) == .benchPress)
        #expect(Exercise.pickerCases.contains(.curl))
        #expect(!Exercise.pickerCases.contains(.curlOneArm))
        #expect(Exercise.pickerCases.count == Exercise.allCases.count - 1)
    }
}
