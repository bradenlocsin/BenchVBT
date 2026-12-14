import Foundation

/// The phone's "Export as CSV": one row per set. Columns are read by name (see
/// scripts/calibrate.py), so new ones can go anywhere; keep existing names stable.
public enum SetCSV {
    public static let columns = ["date", "exercise", "weight_lb", "reps", "spotted_reps", "best_mcv",
                                 "first_rep_mcv", "velocity_loss_pct", "rep_mcvs", "manual",
                                 "last_rep_was_max", "set_id", "detected_reps", "missed_reps",
                                 "failed_attempts", "extra_detections", "detection_outcomes", "edited_at_s",
                                 "threshold_pct", "target_enabled", "first_target_rep", "target_estimated",
                                 "target_haptic_rep", "target_haptic_unix_s", "build", "measured_lift",
                                 "motion_sources", "boot_unix_s", "bottom_s", "top_s", "travel_m", "delivery",
                                 "received_unix_s", "peak_mps", "duration_s", "eccentric_start_s"]
    public static var header: String { columns.joined(separator: ",") }

    public static func row(_ r: SetRecord, timeZone: TimeZone = .current) -> String {
        func num(_ v: Double?, _ digits: Int = 3) -> String { v.map { String(format: "%.\(digits)f", $0) } ?? "" }
        let edits = r.correction
        let event = r.targetEvent
        let m = r.measurement
        let times = m?.detections ?? []
        let original = [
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
        ]
        let correction = [
            r.id.uuidString, String(r.repMCVs.count), String(r.missedReps), String(edits.failed), String(edits.extra),
            edits.outcomes.map(\.rawValue).joined(separator: ";"), num(r.spottedEditedAt?.timeIntervalSince1970, 6)
        ]
        let target: [String] = [
            num(r.thresholdPercent, 1), String(event.enabled), event.firstRep.map(String.init) ?? "",
            String(event.isEstimate), event.hapticRep.map(String.init) ?? "", num(event.requestedAtSeconds, 6)
        ]
        let capture: [String] = [
            m?.build ?? "", m?.exercise.rawValue ?? "", m?.sources.joined(separator: ";") ?? "",
            num(m?.bootReferenceSeconds, 6),
            times.map { num($0.bottom, 5) }.joined(separator: ";"),
            times.map { num($0.top, 5) }.joined(separator: ";"),
            times.map { num($0.travel, 4) }.joined(separator: ";"),
            times.map(\.delivery.rawValue).joined(separator: ";"),
            times.map { num($0.receivedAtSeconds, 6) }.joined(separator: ";"),
            r.repPeakVelocities.map { num($0) }.joined(separator: ";"),
            r.repDurations.map { num($0) }.joined(separator: ";"),
            times.map { num($0.eccentricStart, 5) }.joined(separator: ";")
        ]
        return (original + correction + target + capture).joined(separator: ",")
    }

    /// Header plus every set, oldest first.
    public static func document(_ records: [SetRecord], timeZone: TimeZone = .current) -> String {
        let rows = records.sorted { $0.date < $1.date }.map { row($0, timeZone: timeZone) }
        return ([header] + rows).joined(separator: "\n") + "\n"
    }
}
