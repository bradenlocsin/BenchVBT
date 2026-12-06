import Foundation
import Testing
@testable import VBTCore

private let t0 = Date(timeIntervalSince1970: 1_790_000_000)
private func at(_ days: Double, _ minutes: Double = 0) -> Date { t0.addingTimeInterval(days * 86_400 + minutes * 60) }

private func set(_ w: Double, _ mcvs: [Double], ex: Exercise = .benchPress, day: Double = 0, minute: Double = 0,
                 spotted: Int = 0, allIHad: Bool = false) -> SetRecord {
    let clean = Array(mcvs.prefix(mcvs.count - spotted))
    let best = clean.max()
    return SetRecord(date: at(day, minute), weightLb: w, reps: clean.count, repMCVs: mcvs, bestMCV: best,
                     velocityLossPercent: best.flatMap { b in clean.last.map { VelocityLoss.percent(best: b, current: $0) } },
                     spottedReps: spotted, exercise: ex, lastRepWasMax: allIHad)
}

/// Linear slowdown from `first` by `drop` per rep.
private func reps(_ n: Int, first: Double, drop: Double) -> [Double] { (0..<n).map { first - drop * Double($0) } }

@Suite("Strength estimate")
struct StrengthEstimateTests {
    // MARK: The curl from the research doc (27 Nov, real rep speeds)

    private var curlSets: [SetRecord] {
        [
            set(45, [0.8227, 0.5669, 0.6460, 0.7928, 0.7494, 0.7034, 0.7862, 0.7861, 0.6764, 0.7163], ex: .curl, minute: 0),
            set(90, [0.4736, 0.6306, 0.5904, 0.5550, 0.4356, 0.4497, 0.3139, 0.2924], ex: .curl, minute: 3),
            set(90, [0.7227, 0.6947, 0.6130, 0.5896, 0.4885, 0.4327, 0.3411, 0.2006], ex: .curl, minute: 7),
        ]
    }

    @Test func curlExampleLandsNearEpleyNotTheProfile() throws {
        let est = StrengthEstimator(exercise: .curl)
        // The old Trends number: a profile solved at the borrowed MVT.
        let lvp = try #require(LoadVelocityProfile.fit(sets: curlSets)).estimatedOneRepMax(mvt: Exercise.curl.defaultMVT)
        #expect(lvp > 200)
        // The new estimator never solves the curl profile…
        #expect(est.profileEstimate(curlSets) == nil)
        // …and lands near the 90 × 8 grinder.
        let e = try #require(est.estimate(history: curlSets, asOf: at(0, 30)))
        #expect(e.value >= 105 && e.value <= 125, "got \(e.value)")
        #expect(e.high < 140 && e.low > 95)
        #expect(!e.sources.contains(.profile))
        #expect(e.sources.contains(.velocityRIR))
        #expect(!e.isLowerBound)

        let grinder = try #require(est.estimate(for: curlSets[2], history: curlSets))
        #expect(grinder.value >= 105 && grinder.value <= 125, "got \(grinder.value)")
        #expect(grinder.repsInReserve == 0)
        // The warm-up says "far from failure": a floor, not a max.
        let warmup = try #require(est.estimate(for: curlSets[0], history: curlSets))
        #expect(warmup.isLowerBound)
    }

    // MARK: Load spread guard

    @Test func narrowLoadSpreadGivesNoProfile() {
        // 200 vs 225: 12.5% apart. A tiny speed difference would extrapolate to a huge max.
        let sets = [set(200, [0.45, 0.44]), set(200, [0.46, 0.45]), set(225, [0.44, 0.43])]
        #expect(!StrengthEstimator.hasLoadSpread(sets))
        #expect(StrengthEstimator(exercise: .benchPress).profileEstimate(sets) == nil)
        #expect(StrengthEstimator.hasLoadSpread([set(135, [0.8]), set(170, [0.6])]))
        #expect(!StrengthEstimator.hasLoadSpread([set(135, [0.8]), set(165, [0.6])]))
        // Manual sets don't count toward the spread.
        #expect(!StrengthEstimator.hasLoadSpread([set(135, [0.8]), SetRecord(date: t0, weightLb: 225, reps: 5, isManualEntry: true)]))
    }

    @Test func pulldownAndRowNeverSolveTheProfile() {
        for ex in [Exercise.latPulldown, .row, .tBarRow, .curl] {
            let sets = [60.0, 100, 140, 180].map { w in set(w, [1.2 - 0.004 * w], ex: ex) }
            #expect(StrengthEstimator(exercise: ex).profileEstimate(sets) == nil)
            #expect(!ex.hasPublishedMVT)
        }
        #expect(Exercise.benchPress.hasPublishedMVT)
    }

    // MARK: Synthetic profiles with a known 1RM

    /// Bench with a true 1RM of 300 lb: v = 1.80 − k·w reaches 0.17 m/s at 300.
    private static let k = (1.80 - 0.17) / 300
    private static func v(_ w: Double) -> Double { 1.80 - k * w }

    @Test func multiPointProfileRecoversKnownMax() throws {
        let sets = [135.0, 185, 225, 255, 275].map { w in set(w, [Self.v(w)]) }
        let e = try #require(StrengthEstimator(exercise: .benchPress).profileEstimate(sets))
        #expect(abs(e.estimate.value - 300) < 1)
        #expect(e.estimate.range.contains(300))
        #expect(e.estimate.relativeError <= 0.10 + 1e-9)
    }

    @Test func twoPointProfileMatchesMultiPoint() throws {
        // Two well-spread loads (~45% and ~90%), two sets at one of them so the fit has 3 points.
        let two = [set(135, [Self.v(135)]), set(270, [Self.v(270) + 0.01]), set(270, [Self.v(270) - 0.01])]
        let multi = [135.0, 185, 225, 255, 270].map { w in set(w, [Self.v(w)]) }
        let est = StrengthEstimator(exercise: .benchPress)
        let a = try #require(est.profileEstimate(two)).estimate.value
        let b = try #require(est.profileEstimate(multi)).estimate.value
        #expect(abs(a - b) < 0.03 * 300)
    }

    @Test func profileNeedsAHeavyLoadRelativeToTheMax() {
        // Loads 25% apart but all light (≤ 50% of a 300 lb max): fails the two-point rule.
        let sets = [100.0, 125, 150].map { w in set(w, [Self.v(w)]) }
        #expect(StrengthEstimator(exercise: .benchPress).profileEstimate(sets, reference: 300) == nil)
    }

    @Test func repsInReserveFromSpeedRecoversKnownMax() throws {
        // 1RM 300 → by Epley 240 lb is a 7.5-rep max. Stop at 5 with ~2.5 reps left:
        // speeds fall 0.04 m/s a rep and the last rep is 2.5 drops above failure (0.17).
        let drop = 0.04
        let last = 0.17 + 2.5 * drop
        let mcvs = reps(5, first: last + 4 * drop, drop: drop)
        let s = set(240, mcvs)
        let rir = try #require(RepsInReserve.estimate(cleanMCVs: s.cleanMCVs, failureVelocity: 0.17))
        #expect(abs(rir.reps - 2.5) < 0.3)
        #expect(!rir.isCapped)
        let e = try #require(StrengthEstimator(exercise: .benchPress).estimate(for: s, history: [s]))
        #expect(abs(e.value - 300) < 0.04 * 300, "got \(e.value)")
        // Plain Epley on 5 reps reads low.
        #expect(s.estimatedOneRepMax < e.value - 10)
    }

    @Test func fullDayBlendsRepsAndProfile() throws {
        let failure = 0.17, drop = 0.04
        var sets = [135.0, 185, 225].enumerated().map { i, w in set(w, [Self.v(w), Self.v(w) - 0.02], minute: Double(i) * 4) }
        // 255 is a ~5.3-rep max at 300; do 4 with ~1.3 in reserve.
        let last = failure + 1.3 * drop
        sets.append(set(255, reps(4, first: last + 3 * drop, drop: drop), minute: 20))
        let e = try #require(StrengthEstimator(exercise: .benchPress).estimate(history: sets, asOf: at(0, 60)))
        #expect(e.sources.contains(.profile) && e.sources.contains(.velocityRIR))
        #expect(abs(e.value - 300) < 0.05 * 300, "got \(e.value)")
        #expect(e.range.contains(300))
        #expect(e.relativeError < 0.10)
    }

    // MARK: Failure speed

    @Test func failureVelocityFallsBackUntilThreeGrinders() {
        let g1 = set(225, [0.40, 0.35, 0.28, 0.18])       // 55% loss
        let g2 = set(225, [0.38, 0.30, 0.22, 0.15])       // 61% loss
        let easy = set(185, [0.60, 0.59, 0.58, 0.57])     // 5% loss
        let fb = FailureVelocity.learn(from: [g1, g2, easy], fallback: 0.17)
        #expect(!fb.isPersonal && fb.velocity == 0.17 && fb.grinderSets == 2)

        let g3 = set(230, [0.30, 0.22, 0.12])
        let spotted = set(235, [0.30, 0.20, 0.08], spotted: 1) // last clean 0.20
        let learned = FailureVelocity.learn(from: [g1, g2, easy, g3, spotted], fallback: 0.17)
        #expect(learned.isPersonal)
        // Inferred from slowdown and a spotter, not marked "all I had": no narrower range.
        #expect(!learned.isConfirmed)
        #expect(learned.grinderSets == 4)
        // Slowest three last reps: 0.12, 0.15, 0.18 → median 0.15.
        #expect(abs(learned.velocity - 0.15) < 1e-9)
        // "Last rep was all I had" counts even without a big slowdown.
        #expect(FailureVelocity.isGrinder(set(315, [0.16], allIHad: true)))
        #expect(!FailureVelocity.isGrinder(easy))
    }

    @Test func setsStoppedAtAThirtyPercentTargetDoNotTeachFailureSpeed() {
        // 30–45% velocity loss: sets ended on target with reps left, last reps ~0.33 m/s.
        let target = [
            set(185, [0.50, 0.46, 0.41, 0.35]),       // 30%
            set(185, [0.49, 0.45, 0.40, 0.33]),       // 33%
            set(195, [0.47, 0.42, 0.36, 0.30]),       // 36%
            set(195, [0.48, 0.42, 0.35, 0.27]),       // 44%
        ]
        #expect(target.allSatisfy { !FailureVelocity.isGrinder($0) })
        let f = FailureVelocity.learn(from: target, fallback: 0.17)
        #expect(f == FailureVelocity(velocity: 0.17, grinderSets: 0, isPersonal: false))
    }

    @Test func threeAllIHadSetsTeachAConfirmedFailureSpeed() throws {
        let maxed = [
            set(255, [0.34, 0.28, 0.22], allIHad: true),
            set(260, [0.30, 0.20], allIHad: true),
            set(265, [0.24], allIHad: true),
        ]
        // A slowdown-only grinder slower than all of them is ignored once 3 are confirmed.
        let inferred = set(225, [0.40, 0.30, 0.20, 0.10])
        let f = FailureVelocity.learn(from: maxed + [inferred], fallback: 0.17)
        #expect(f.isPersonal && f.isConfirmed)
        #expect(f.grinderSets == 4)
        // Last reps 0.20, 0.22, 0.24 → median 0.22.
        #expect(abs(f.velocity - 0.22) < 1e-9)
        // Confirmed failure speed narrows the reps-based range.
        let s = set(245, [0.36, 0.32, 0.28])
        let est = StrengthEstimator(exercise: .benchPress)
        let narrow = try #require(est.repsEstimate(for: s, failure: f)).estimate
        let wide = try #require(est.repsEstimate(for: s, failure: FailureVelocity(velocity: 0.22, grinderSets: 4, isPersonal: true))).estimate
        #expect(narrow.relativeError < wide.relativeError)
    }

    @Test func implausiblyFastLearnedFailureSpeedFallsBack() {
        // Three "all I had" sets ending at 0.30+ m/s on bench: more than 1.5 × 0.17, a misread.
        let sets = [0.30, 0.32, 0.34].map { set(225, [$0 + 0.1, $0], allIHad: true) }
        let f = FailureVelocity.learn(from: sets, fallback: 0.17)
        #expect(!f.isPersonal && f.velocity == 0.17 && f.grinderSets == 3)
    }

    @Test func lastRepWasMaxMeansNoRepsInReserve() throws {
        let s = set(275, [0.30, 0.27, 0.25], allIHad: true)
        let e = try #require(StrengthEstimator(exercise: .benchPress).repsEstimate(for: s, failure: .init(velocity: 0.17, grinderSets: 0, isPersonal: false)))
        #expect(e.estimate.repsInReserve == 0)
        #expect(abs(e.estimate.value - OneRepMax.epley(weightLb: 275, reps: 3)) < 1e-9)
        let single = set(315, [0.15], allIHad: true)
        #expect(StrengthEstimator(exercise: .benchPress).estimate(for: single, history: [single])?.value == 315)
    }

    // MARK: Manual sets and edge cases

    @Test func manualSetAssumesFailureAndRangesUp() throws {
        let m = SetRecord(date: t0, weightLb: 225, reps: 5, isManualEntry: true)
        let e = try #require(StrengthEstimator(exercise: .benchPress).estimate(for: m, history: [m]))
        #expect(e.assumesFailure)
        #expect(abs(e.value - OneRepMax.epley(weightLb: 225, reps: 5)) < 1e-9)
        #expect(e.high > e.value * 1.05)
        #expect(e.repsInReserve == nil)
    }

    private func testedMax(_ w: Double, day: Double) -> SetRecord {
        SetRecord(date: at(day), weightLb: w, reps: 1, isManualEntry: true, lastRepWasMax: true)
    }

    @Test func testedMaxIsRecognised() {
        #expect(testedMax(300, day: 0).isTestedMax)
        #expect(!SetRecord(date: at(0), weightLb: 300, reps: 1, isManualEntry: true).isTestedMax)
        #expect(!SetRecord(date: at(0), weightLb: 300, reps: 2, isManualEntry: true, lastRepWasMax: true).isTestedMax)
    }

    @Test func freshTestedMaxDominatesThenFades() throws {
        let est = StrengthEstimator(exercise: .benchPress)
        // Recent training: a hand-logged 250 × 5 (assumes failure, ~292, wide range).
        func recent(_ day: Double) -> SetRecord {
            SetRecord(date: at(day), weightLb: 250, reps: 5, isManualEntry: true)
        }
        let without = try #require(est.estimate(history: [recent(200)], asOf: at(200)))
        let fresh = try #require(est.estimate(history: [testedMax(320, day: 179), recent(200)], asOf: at(200)))
        let old = try #require(est.estimate(history: [testedMax(320, day: 60), recent(200)], asOf: at(200)))
        let ancient = try #require(est.estimate(history: [testedMax(320, day: 0), recent(200)], asOf: at(200)))
        // 3 weeks old: pulls the estimate most of the way to the test.
        #expect(fresh.value > 310 && fresh.sources.contains(.testedMax))
        // 20 weeks old: still counts, but much less.
        #expect(old.value > without.value && old.value < fresh.value)
        // Past 24 weeks: ignored.
        #expect(abs(ancient.value - without.value) < 1e-9 && !ancient.sources.contains(.testedMax))
    }

    @Test func noSetsMeansNoEstimate() {
        let est = StrengthEstimator(exercise: .squat)
        #expect(est.estimate(history: [], asOf: t0) == nil)
        // Sets of another lift are ignored.
        #expect(est.estimate(history: [set(225, [0.5, 0.4])], asOf: at(1)) == nil)
    }

    @Test func fractionalEpleyIsContinuous() {
        #expect(OneRepMax.epley(weightLb: 200, totalReps: 1) == 200)
        #expect(abs(OneRepMax.epley(weightLb: 200, totalReps: 2) - OneRepMax.epley(weightLb: 200, reps: 2)) < 1e-9)
        #expect(abs(OneRepMax.epley(weightLb: 200, totalReps: 5) - OneRepMax.epley(weightLb: 200, reps: 5)) < 1e-9)
        let a = OneRepMax.epley(weightLb: 200, totalReps: 1.5)
        #expect(a > 200 && a < OneRepMax.epley(weightLb: 200, reps: 2))
    }

    @Test func blendTightensWhenMethodsAgreeAndWidensWhenTheyDont() throws {
        let reps = E1RMEstimate(value: 300, relativeError: 0.06, sources: [.reps, .velocityRIR])
        let agree = E1RMEstimate(value: 302, relativeError: 0.10, sources: [.profile])
        let b = try #require(StrengthEstimator.blend([reps, agree]))
        #expect(b.relativeError < 0.06)
        #expect(b.value > 300 && b.value < 302)
        let disagree = E1RMEstimate(value: 250, relativeError: 0.10, sources: [.profile])
        let c = try #require(StrengthEstimator.blend([reps, disagree]))
        #expect(c.high - c.low >= 50 * 0.9)
        #expect(StrengthEstimator.blend([]) == nil)
    }

    @Test func singleMisreadSlowRepDoesNotFakeFailure() throws {
        // Steady 0.50 m/s set with one misread 0.15 last rep: the two-rep average keeps RIR > 0.
        let rir = try #require(RepsInReserve.estimate(cleanMCVs: [0.52, 0.51, 0.50, 0.50, 0.15], failureVelocity: 0.17))
        #expect(rir.reps > 1)
        let noisyMiddle = try #require(RepsInReserve.estimate(cleanMCVs: [0.52, 0.15, 0.50, 0.49, 0.48], failureVelocity: 0.17))
        #expect(noisyMiddle.reps > 3)
    }

    @Test func lastRepWasMaxDecodesFromOlderRecords() throws {
        let old = #"{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","date":"2026-11-27T14:58:51Z","weightLb":90,"reps":8}"#
        let r = try #require(SyncProtocol.decode(SetRecord.self, from: Data(old.utf8)))
        #expect(!r.lastRepWasMax)
        var s = set(225, [0.3, 0.2])
        s.lastRepWasMax = true
        let round = try #require(SyncProtocol.encode(s).flatMap { SyncProtocol.decode(SetRecord.self, from: $0) })
        #expect(round.lastRepWasMax)
    }
}

@Suite("PR projection")
struct PRProjectionTests {
    private func series(days: [Double], _ f: (Double) -> Double) -> [PRProjection.Point] {
        days.map { PRProjection.Point(date: at($0), value: f($0)) }
    }

    @Test func needsFourWeeksAndSixSessions() {
        let fiveSessions = series(days: [0, 7, 14, 21, 35]) { 200 + $0 }
        #expect(PRProjection.project(fiveSessions, now: at(36)) == .notEnoughData(sessions: 5, weeks: 5))
        let threeWeeks = series(days: [0, 3, 7, 10, 14, 17, 21]) { 200 + $0 }
        if case .notEnoughData = PRProjection.project(threeWeeks, now: at(22)) {} else { Issue.record("expected not enough data") }
        // Stale: last session two months ago.
        let old = series(days: [0, 5, 10, 15, 20, 30]) { 200 + $0 }
        #expect(PRProjection.project(old, now: at(90)) == .tooOld(daysSinceLast: 60))
    }

    // Review repros: a cluster of sessions in one week plus one later session used to fit a
    // trend and extrapolate "now" past every data point.

    @Test func clusteredThenOldSessionsAreTooOldNotRising() {
        let pts = series(days: [0, 1, 2, 3, 4, 30]) { [0: 180, 1: 182, 2: 181, 3: 183, 4: 184, 30: 182][Int($0)]! }
        // Was "rising", Now ≈ 191 (above every session).
        #expect(PRProjection.project(pts, now: at(58)) == .tooOld(daysSinceLast: 28))
        // Even right after the last session, one busy week and one later day are two weeks of
        // evidence, not a trend.
        #expect(PRProjection.project(pts, now: at(31)) == .notEnoughData(sessions: 6, weeks: 2))
    }

    @Test func flatNoiseInOneWeekIsNotATrend() {
        let pts = series(days: [0, 1, 2, 3, 4, 30]) { [0: 200, 1: 195, 2: 207, 3: 199, 4: 209, 30: 200][Int($0)]! }
        // Was "rising", current 204.4.
        #expect(PRProjection.project(pts, now: at(31)) == .notEnoughData(sessions: 6, weeks: 2))
        // With weekly sessions after the burst it's flat, and "now" stays within recent weeks.
        let more = pts + series(days: [9, 16, 23]) { _ in 200 }
        guard case let .flat(current, _, _) = PRProjection.project(more, now: at(31)) else {
            Issue.record("expected flat"); return
        }
        #expect(current >= 200 - 1e-9 && current <= 200 + 1e-9)
    }

    @Test func steadyWeeklyGainStillProjectsUp() throws {
        // Two sessions a week for 8 weeks, gaining ~2 lb a week from 200.
        let days = (0..<8).flatMap { [Double($0) * 7, Double($0) * 7 + 3] }
        let pts = series(days: days) { 200 + 2 * $0 / 7 }
        guard case let .rising(current, targets, sessions) = PRProjection.project(pts, now: at(53)) else {
            Issue.record("expected rising"); return
        }
        #expect(sessions == 16)
        // "Now" is the trend at the last session (day 52 ≈ 214.9), not extrapolated.
        #expect(current <= 200 + 2 * 52.0 / 7 + 1e-9 && current > 210)
        #expect(targets[0].value > current && targets[1].value > targets[0].value)
    }

    @Test func risingTrendProjectsSlowingGainsWithinTheCap() throws {
        // 220 + 15·log(weeks + 1): fast early, slower later.
        let days: [Double] = [0, 4, 8, 12, 16, 20, 24, 28, 32, 36, 40, 44]
        let pts = series(days: days) { 220 + 15 * log($0 / 7 + 1) }
        guard case let .rising(current, targets, sessions) = PRProjection.project(pts, now: at(45)) else {
            Issue.record("expected rising"); return
        }
        #expect(sessions == 12)
        #expect(abs(current - (220 + 15 * log(45.0 / 7 + 1))) < 1)
        #expect(targets.map(\.weeksAhead) == [4, 12])
        let four = targets[0], twelve = targets[1]
        #expect(four.value > current && twelve.value > four.value)
        // Slowing: weeks 4–12 add less per week than weeks 0–4.
        #expect((twelve.value - four.value) / 8 < (four.value - current) / 4)
        for t in targets {
            #expect(t.value - current <= current * PRProjection.maxWeeklyGain * Double(t.weeksAhead) + 1e-9)
            #expect(t.low < t.value && t.high > t.value)
        }
        #expect(twelve.high - twelve.low > four.high - four.low)
    }

    @Test func implausiblyFastTrendIsCapped() throws {
        // +5 lb every 3 days on a straight line: ~4%/week. A beginner squatter (1.0× body weight)
        // with only 4 weeks of history is held to the early cap of 0.5%/week.
        let pts = series(days: (0...10).map { Double($0) * 3 }) { 200 + 5 * $0 / 3 }
        let ctx = PRProjection.CapContext(exercise: .squat, bodyWeightLb: 250)
        guard case let .rising(current, targets, _) = PRProjection.project(pts, now: at(31), context: ctx) else {
            Issue.record("expected rising"); return
        }
        #expect(targets.allSatisfy { $0.isCapped })
        let d12 = PRProjection.horizonDiscount(12)
        #expect(abs(targets[1].value - current * (1 + 0.005 * 12 * d12)) < 1e-6)
    }

    @Test func capShrinksAsRelativeStrengthRises() {
        let novice = PRProjection.weeklyCap(e1RM: 200, context: .init(exercise: .squat, bodyWeightLb: 200), historyWeeks: 20)
        let mid = PRProjection.weeklyCap(e1RM: 325, context: .init(exercise: .squat, bodyWeightLb: 200), historyWeeks: 20)
        let elite = PRProjection.weeklyCap(e1RM: 500, context: .init(exercise: .squat, bodyWeightLb: 200), historyWeeks: 20)
        #expect(abs(novice - 0.01) < 1e-12)
        #expect(abs(elite - 0.001) < 1e-12)
        #expect(novice > mid && mid > elite)
        // Unknown body weight = middle of the range.
        let unknown = PRProjection.weeklyCap(e1RM: 999, context: .init(exercise: .squat), historyWeeks: 20)
        #expect(abs(unknown - (0.01 * 0.001).squareRoot()) < 1e-12)
        // Upper body gets 75%, and a short history is held to 0.5%/week.
        let bench = PRProjection.weeklyCap(e1RM: 150, context: .init(exercise: .benchPress, bodyWeightLb: 200), historyWeeks: 20)
        #expect(abs(bench - 0.0075) < 1e-12)
        let early = PRProjection.weeklyCap(e1RM: 200, context: .init(exercise: .squat, bodyWeightLb: 200), historyWeeks: 5)
        #expect(abs(early - 0.005) < 1e-12)
    }

    @Test func horizonDiscountSlowsLongerProjections() {
        #expect(abs(PRProjection.horizonDiscount(4) - 1) < 1e-12)
        let d12 = PRProjection.horizonDiscount(12)
        #expect(d12 > 0.75 && d12 < 0.85)
    }

    @Test func aLongBreakStartsTheTrendOver() {
        // A strong old trend, then 6 weeks off, then two weeks back: not enough new data.
        let old = series(days: [0, 7, 14, 21, 28, 35]) { 200 + $0 }
        let back = series(days: [80, 84, 88, 92]) { _ in 210 }
        if case .notEnoughData = PRProjection.project(old + back, now: at(93)) {} else {
            Issue.record("expected the trend to restart after the break")
        }
    }

    @Test func flatOrFallingSaysSo() {
        let flat = series(days: [0, 5, 10, 15, 20, 25, 30]) { d in 250 + (Int(d) % 10 == 0 ? 2 : -2) }
        if case .flat = PRProjection.project(flat, now: at(31)) {} else { Issue.record("expected flat") }
        let falling = series(days: [0, 5, 10, 15, 20, 25, 30]) { 260 - $0 / 2 }
        guard case let .flat(_, change, _) = PRProjection.project(falling, now: at(31)) else {
            Issue.record("expected flat/falling"); return
        }
        #expect(change < -5)
    }

    @Test func oneBadDayDoesNotSwingTheTrend() throws {
        let days: [Double] = [0, 4, 8, 12, 16, 20, 24, 28, 32, 36]
        let clean = series(days: days) { 220 + 12 * log($0 / 7 + 1) }
        var outlier = clean
        outlier[9].value = 400 // a misread day
        guard case let .rising(a, ta, _) = PRProjection.project(clean, now: at(37)),
              case let .rising(b, tb, _) = PRProjection.project(outlier, now: at(37)) else {
            Issue.record("expected rising"); return
        }
        #expect(abs(a - b) < 3)
        #expect(abs(ta[1].value - tb[1].value) < 4)
    }

    @Test func dailyEstimatesSkipLightOnlyDays() {
        let est = StrengthEstimator(exercise: .benchPress)
        let heavy = SetRecord(date: at(0), weightLb: 255, reps: 4, repMCVs: [0.34, 0.30, 0.26, 0.22], bestMCV: 0.34,
                              velocityLossPercent: 35)
        let light = SetRecord(date: at(2), weightLb: 95, reps: 5, repMCVs: [1.2, 1.2, 1.19, 1.2, 1.18], bestMCV: 1.2,
                              velocityLossPercent: 2)
        let pts = est.dailyEstimates([heavy, light], calendar: Calendar(identifier: .gregorian))
        #expect(pts.count == 1)
    }
}
