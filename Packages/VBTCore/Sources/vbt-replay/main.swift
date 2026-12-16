import Foundation
import VBTCore

// Accept both calibration folders' CSV files and kept single-set JSON exports.
// WINDOW=27.0,32.5 prints phases relative to the start of each sensor segment.
// EXERCISE=squat overrides the lift for a replay without changing the recording.
let paths = CommandLine.arguments.dropFirst()
guard !paths.isEmpty else {
    print("usage: vbt-replay motion200.csv|Repvel-trace.json [...]")
    exit(2)
}

private let overrideLift = ProcessInfo.processInfo.environment["EXERCISE"].map { Exercise(stored: $0) }

private func replayCSV(_ url: URL) throws {
    let meta = url.deletingLastPathComponent().appending(path: "meta.json")
    let info = (try? Data(contentsOf: meta)).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
    let metadata = info?["metadata"] as? [String: Any]
    let exercise = Exercise(stored: metadata?["exercise"] as? String)
    let csv = try String(contentsOf: url, encoding: .utf8)
    _ = replay(csv, path: url.path, lift: overrideLift ?? exercise, source: metadata?["source"] as? String)
}

private func replayTrace(_ url: URL) throws {
    let data = try Data(contentsOf: url)
    guard let trace = SyncProtocol.decode(MotionTrace.self, from: data), !trace.segments.isEmpty else {
        throw CocoaError(.fileReadCorruptFile)
    }
    let record = trace.set
    let lift = overrideLift ?? record.measurement?.exercise ?? record.exercise
    print("── \(url.lastPathComponent)  [\(lift.name)]  \(record.repMCVs.count) detected, \(record.reps) completed, \(record.missedReps) unmeasured, \(record.failedAttempts) failed, \(record.spottedReps) spotted, \(record.correction.extra) extra")
    if let measurement = record.measurement {
        let target = measurement.target
        print("   build \(measurement.build) · \(measurement.sources.joined(separator: " → "))")
        if target.enabled {
            let hit = target.firstRep.map { "detection \($0)" } ?? "not reached"
            let request = target.hapticRep.map { "detection \($0)" } ?? "none"
            print("   recorded target \(hit) · target buzz request \(request)")
        }
        for (i, timing) in measurement.detections.enumerated() {
            let lag = timing.receivedAtSeconds - (measurement.bootReferenceSeconds + timing.top)
            let outcomes = record.correction.outcomes
            let outcome = outcomes.indices.contains(i) ? outcomes[i].label : "unknown"
            print(String(format: "   watch #%d  %@  top to app %+.2fs  %@", i + 1, timing.delivery.rawValue, lag, outcome))
        }
    }
    var count = 0
    for (index, csv) in trace.segments.enumerated() {
        let source = trace.source(at: index)
        let label = "part \(index + 1) · \(source ?? "unknown source")"
        count += replay(csv, path: label, lift: lift, source: source)
    }
    if ProcessInfo.processInfo.environment["WINDOW"] == nil {
        print("   total replay detections \(count) · watch detections \(record.repMCVs.count)")
    }
}

var hadError = false
for path in paths {
    let url = URL(fileURLWithPath: path)
    do {
        if url.pathExtension.lowercased() == "json" { try replayTrace(url) }
        else { try replayCSV(url) }
    } catch {
        print("Could not replay \(url.lastPathComponent). \(error.localizedDescription)")
        hadError = true
    }
}
if hadError { exit(1) }

private func replay(_ csv: String, path: String, lift: Exercise, source: String?) -> Int {
    var config = lift.detectorConfig
    if source == "100 Hz" { config.nominalSampleRate = 100 }
    if let arcConfig = lift.arcConfig {
        let arc = DebugTrace.arcSamples(csv: csv)
        guard let t0 = arc.first?.t else { print("── \(path): no gyro columns (recorded before gyro logging)"); return 0 }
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
        return d.reps.count
    }
    let samples = DebugTrace.samples(csv: csv)
    guard let t0 = samples.first?.t else { print("── \(path)  no motion samples"); return 0 }
    if let w = ProcessInfo.processInfo.environment["WINDOW"]?.split(separator: ",").compactMap({ Double($0) }), w.count == 2 {
        let win = samples.filter { $0.t - t0 >= w[0] && $0.t - t0 <= w[1] }
        for (sign, a, b, d) in SegmentAnalyzer.phaseSummary(win.map { var s = $0; if config.invertVertical { s.a = -s.a }; return s }, config: config) {
            print(String(format: "   phase %@ %6.2f–%6.2f  disp %+.3f m", sign > 0 ? "UP  " : "DOWN", a - t0, b - t0, d))
        }
        return 0
    }
    let d = RepDetector(config: config)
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
    return d.reps.count
}
