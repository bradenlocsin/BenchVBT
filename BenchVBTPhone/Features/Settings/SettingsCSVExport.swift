import CoreTransferable
import Foundation
import UniformTypeIdentifiers
import VBTCore

/// All sets as a CSV file, generated when the share sheet asks for it.
struct SettingsCSVExport: Transferable, Sendable {
    let records: [SetRecord]

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .commaSeparatedText) { export in
            let stamp = Date.now.formatted(.iso8601.year().month().day())
            let url = FileManager.default.temporaryDirectory.appending(path: "BenchVBT-sets-\(stamp).csv")
            try export.csv.write(to: url, atomically: true, encoding: .utf8)
            return SentTransferredFile(url)
        }
    }

    var csv: String {
        let header = "date,weight_lb,reps,spotted_reps,best_mcv,first_rep_mcv,velocity_loss_pct,rep_mcvs,manual"
        let dateStyle = Date.ISO8601FormatStyle(timeZone: .current)
        func num(_ v: Double?, _ digits: Int = 3) -> String { v.map { String(format: "%.\(digits)f", $0) } ?? "" }
        let rows = records.sorted { $0.date < $1.date }.map { r in
            [
                r.date.formatted(dateStyle),
                String(format: r.weightLb.rounded() == r.weightLb ? "%.0f" : "%.1f", r.weightLb),
                String(r.reps),
                String(r.spottedReps),
                num(r.bestMCV),
                num(r.firstRepMCV),
                num(r.velocityLossPercent, 1),
                r.repMCVs.map { String(format: "%.3f", $0) }.joined(separator: ";"),
                r.isManualEntry ? "true" : "false",
            ].joined(separator: ",")
        }
        return ([header] + rows).joined(separator: "\n") + "\n"
    }
}
