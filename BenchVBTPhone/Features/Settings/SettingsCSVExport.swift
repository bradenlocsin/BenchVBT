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

    /// Columns and formatting live in `SetCSV` (tested in VBTCore).
    var csv: String { SetCSV.document(records) }
}
