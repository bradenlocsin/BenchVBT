import Foundation
import VBTCore

// Replays a watch debug dump through the rep detector.
//   swift run vbt-replay path/to/motion200.csv [more.csv ...]
//   WINDOW=27.0,32.5 swift run vbt-replay file.csv   # print velocity phases in a time window
//   EXERCISE=squat swift run vbt-replay file.csv     # override the lift (default: from meta.json, else bench)
let paths = CommandLine.arguments.dropFirst()
guard !paths.isEmpty else {
    print("usage: vbt-replay motion200.csv [...]")
    exit(2)
}
/// The lift recorded in the dump's meta.json, unless EXERCISE overrides it.
func exercise(for csv: URL) -> Exercise {
    if let e = ProcessInfo.processInfo.environment["EXERCISE"] { return Exercise(stored: e) }
    let meta = csv.deletingLastPathComponent().appending(path: "meta.json")
    guard let data = try? Data(contentsOf: meta),
          let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
          let m = json["metadata"] as? [String: Any] else { return .benchPress }
    return Exercise(stored: m["exercise"] as? String)
}

for path in paths {
    let url = URL(fileURLWithPath: path)
    let lift = exercise(for: url)
    if let arcConfig = lift.arcConfig {
        let arc = DebugTrace.arcSamples(csv: try String(contentsOf: url, encoding: .utf8))
        guard let t0 = arc.first?.t else { print("── \(path): no gyro columns (recorded before gyro logging)"); continue }
        print("── \(path)  [\(lift.name), gyro]  (\(arc.count) samples)")
        for (deg, a, b, rise, purity) in ArcRepDetector.sweepSummary(arc, config: arcConfig) {
            print(String(format: "   sweep %+5.0f°  %6.2f–%6.2f  rise %+.2f m  axis %.0f%%", deg, a - t0, b - t0, rise, purity * 100))
        }
        let d = ArcRepDetector(config: arcConfig)
        var live: [(Double, RepResult)] = []
        for s in arc { for r in d.process(s) { live.append((s.t, r)) } }
        let flushed = d.flush()
        for r in d.reps {
            let emitted = live.first { $0.1.index == r.index }.map { String(format: "live +%.2fs", $0.0 - r.topTime) } ?? "at flush"
            print(String(format: "   rep %d  %6.2f–%6.2f  MCV %.2f  peak %.2f  arc %.2f m (%.0f°)  %@", r.index, r.bottomTime - t0, r.topTime - t0,
                         r.meanConcentricVelocity, r.peakConcentricVelocity, r.concentricDisplacement,
                         r.concentricDisplacement / arcConfig.limbLength * 180 / .pi, emitted))
        }
        print("   → \(d.reps.count) reps (\(flushed.count) only at flush)")
        continue
    }
    let samples = try DebugTrace.samples(contentsOf: url)
    guard let t0 = samples.first?.t else { continue }
    if let w = ProcessInfo.processInfo.environment["WINDOW"]?.split(separator: ",").compactMap({ Double($0) }), w.count == 2 {
        let win = samples.filter { $0.t - t0 >= w[0] && $0.t - t0 <= w[1] }
        for (sign, a, b, d) in SegmentAnalyzer.phaseSummary(win.map { var s = $0; if lift.detectorConfig.invertVertical { s.a = -s.a }; return s }, config: lift.detectorConfig) {
            print(String(format: "   phase %@ %6.2f–%6.2f  disp %+.3f m", sign > 0 ? "UP  " : "DOWN", a - t0, b - t0, d))
        }
        continue
    }
    let d = RepDetector(config: lift.detectorConfig)
    var live: [(Double, RepResult)] = []
    for s in samples { for r in d.process(s) { live.append((s.t, r)) } }
    let flushed = d.flush()
    print("── \(path)  [\(lift.name)]  (\(samples.count) samples, \(String(format: "%.1f", samples.last!.t - t0)) s)")
    for e in d.events {
        switch e {
        case .segmentStart(let t): print(String(format: "   seg  start %6.2f", t - t0))
        case .segmentEnd(let t): print(String(format: "   seg  end   %6.2f", t - t0))
        case .rep(let r):
            let emitted = live.first { $0.1.index == r.index }.map { String(format: "live @%.2f (+%.2fs)", $0.0 - t0, $0.0 - r.topTime) } ?? "at flush"
            print(String(format: "   rep %d  bottom %6.2f  top %6.2f  conc %.2fs  MCV %.2f  peak %.2f  ROM %.2fm  %@",
                         r.index, r.bottomTime - t0, r.topTime - t0, r.concentricDuration,
                         r.meanConcentricVelocity, r.peakConcentricVelocity, r.concentricDisplacement, emitted))
        }
    }
    print("   → \(d.reps.count) reps (\(flushed.count) only at flush)")
}
