import Foundation

/// The phone's "Export as CSV": one row per set. Columns are read by name (see
/// scripts/calibrate.py), so new ones can go anywhere; keep existing names stable.
public enum SetCSV {
    public static let columns = ["date", "exercise", "weight_lb", "reps", "spotted_reps", "best_mcv",
                                 "first_rep_mcv", "velocity_loss_pct", "rep_mcvs", "manual",
                                 "last_rep_was_max"]
    public static var header: String { columns.joined(separator: ",") }

    public static func row(_ r: SetRecord, timeZone: TimeZone = .current) -> String {
        func num(_ v: Double?, _ digits: Int = 3) -> String { v.map { String(format: "%.\(digits)f", $0) } ?? "" }
        return [
            r.date.formatted(Date.ISO8601FormatStyle(timeZone: timeZone)),
            r.exercise.rawValue,
            String(format: r.weightLb.rounded() == r.weightLb ? "%.0f" : "%.1f", r.weightLb),
            String(r.reps),
            String(r.spottedReps),
            num(r.bestMCV),
            num(r.firstRepMCV),
            num(r.velocityLossPercent, 1),
            r.repMCVs.map { String(format: "%.3f", $0) }.joined(separator: ";"),
            r.isManualEntry ? "true" : "false",
            r.lastRepWasMax ? "true" : "false",
        ].joined(separator: ",")
    }

    /// Header plus every set, oldest first.
    public static func document(_ records: [SetRecord], timeZone: TimeZone = .current) -> String {
        let rows = records.sorted { $0.date < $1.date }.map { row($0, timeZone: timeZone) }
        return ([header] + rows).joined(separator: "\n") + "\n"
    }
}
