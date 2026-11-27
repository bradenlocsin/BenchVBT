import Foundation
import SwiftData
import VBTCore

/// Realistic sample history for the simulator / screenshots. Launch with `-demo` to wipe
/// the store and load it. Never used unless that argument is passed.
enum DemoData {
    static var isRequested: Bool { ProcessInfo.processInfo.arguments.contains("-demo") }

    @MainActor
    static func loadIfRequested(into context: ModelContext) {
        guard isRequested else { return }
        try? context.delete(model: BenchSet.self)
        try? context.delete(model: BodyWeightEntry.self)
        for r in makeRecords() { context.insert(BenchSet(record: r)) }
        for e in makeBodyWeights() { context.insert(e) }
        try? context.save()
    }

    /// ~7 weeks, two sessions a week, slowly getting stronger.
    static func makeRecords(now: Date = .now) -> [SetRecord] {
        var rng = Rng(seed: 2026)
        let cal = Calendar.current
        var out: [SetRecord] = []
        let sessions = 14
        for k in 0..<sessions {
            // Every 3–4 days going back from today.
            let daysAgo = (sessions - 1 - k) * 7 / 2
            guard let day = cal.date(byAdding: .day, value: -daysAgo, to: cal.startOfDay(for: now)),
                  var t = cal.date(bySettingHour: 17, minute: 30, second: 0, of: day) else { continue }
            let progress = Double(k) / Double(sessions - 1)
            let e1rm = 246 + 16 * progress                     // 246 → 262 lb
            func velocity(_ w: Double) -> Double { 1.85 - (1.85 - OneRepMax.benchMVT) * w / e1rm }

            let top: [Double] = k % 2 == 0 ? [205, 225, 225] : [215, 225, 235]
            let plan: [(Double, Int?)] = [(135, 5), (185, 3)] + top.map { ($0, nil) }
            for (w, fixedReps) in plan {
                let v1 = velocity(w) * (1 + rng.normal() * 0.03)
                var mcvs: [Double] = []
                for i in 0..<15 {
                    let fatigue = 1 - 0.045 * pow(Double(i), 1.25)
                    let v = max(0.12, v1 * fatigue * (1 + rng.normal() * 0.025) + (i == 1 ? 0.01 : 0))
                    mcvs.append(v)
                    let best = mcvs.max()!
                    let loss = (best - v) / best * 100
                    if let fixedReps, mcvs.count >= fixedReps { break }
                    if fixedReps == nil, loss >= 22 || v < 0.2 { break }
                }
                let best = mcvs.max()!
                out.append(SetRecord(
                    date: t, weightLb: w, reps: mcvs.count, repMCVs: mcvs,
                    repPeakVelocities: mcvs.map { $0 * (1.65 + rng.normal() * 0.05) },
                    repDurations: mcvs.enumerated().map { i, v in 1.0 + 0.45 / max(v, 0.2) + Double(i) * 0.04 },
                    bestMCV: best,
                    velocityLossPercent: VelocityLoss.percent(best: best, current: mcvs.last!),
                    thresholdPercent: 20))
                t = t.addingTimeInterval(fixedReps == nil ? 240 : 120)
            }
        }
        // Pre-app history, as on the watch.
        var nov19 = DateComponents(); nov19.year = 2026; nov19.month = 11; nov19.day = 19; nov19.hour = 12
        if let d = cal.date(from: nov19), d < now {
            out.append(SetRecord(date: d, weightLb: 225, reps: 5, isManualEntry: true))
        }
        return out
    }

    /// Morning weigh-ins most days for ~10 weeks, drifting 187 → 184 lb with daily noise.
    static func makeBodyWeights(now: Date = .now) -> [BodyWeightEntry] {
        var rng = Rng(seed: 77)
        let cal = Calendar.current
        var out: [BodyWeightEntry] = []
        for daysAgo in stride(from: 70, through: 0, by: -1) {
            if rng.next() < 0.25 { continue } // skipped days
            guard let day = cal.date(byAdding: .day, value: -daysAgo, to: cal.startOfDay(for: now)),
                  let t = cal.date(bySettingHour: 7, minute: Int(rng.next() * 40), second: 0, of: day) else { continue }
            let trend = 184.0 + 3.0 * Double(daysAgo) / 70
            let lb = (trend + rng.normal() * 0.6 + sin(Double(daysAgo) / 3) * 0.3) * 10
            out.append(BodyWeightEntry(date: t, weightLb: lb.rounded() / 10))
        }
        return out
    }

    private struct Rng {
        var state: UInt64
        init(seed: UInt64) { state = seed }
        mutating func next() -> Double {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            return Double(state >> 11) / Double(1 << 53)
        }
        mutating func normal() -> Double {
            let u1 = max(next(), 1e-12), u2 = next()
            return (-2 * log(u1)).squareRoot() * cos(2 * .pi * u2)
        }
    }
}
