import Foundation
import VBTCore

/// Captures raw + processed signals for one set so detection can be calibrated against
/// slo-mo video. Written to Documents/Debug/set-YYYYMMDD-HHMMSS/.
struct DebugRecorder {
    struct Metadata: Codable {
        var setStart: Date
        var weightLb: Double
        var exercise: String = Exercise.benchPress.rawValue
        var source: String
        /// Wall-clock time corresponding to sensor timestamp 0 (boot). Sensor t + this = wall clock.
        var bootReference: Date
        /// What happened around the set: where it was started and ended from, and workout or
        /// sensor problems (e.g. why it ran at 100 Hz). "HH:mm:ss message", oldest first.
        var notes: [String] = []
        var setID: UUID?
        var build: String?
        var segment: Int = 1
    }

    /// ~10 min of 800 Hz data, then stop recording (keeps memory bounded).
    private static let maxRawSamples = 800 * 600
    private static let maxMotionSamples = 200 * 600

    var metadata: Metadata
    var config: RepDetectorConfig
    var events: [DetectorEvent] = []
    private var motionRows: [String] = []
    private var rawRows: [String] = []
    var motionCSV: String {
        (["t,ua_x,ua_y,ua_z,g_x,g_y,g_z,a_up_mps2,rr_x,rr_y,rr_z"] + motionRows).joined(separator: "\n") + "\n"
    }

    init(metadata: Metadata, config: RepDetectorConfig) {
        self.metadata = metadata
        self.config = config
        motionRows.reserveCapacity(200 * 90)

    }

    mutating func recordMotion(_ f: MotionFrame, verticalAccel a: Double) {
        guard motionRows.count < Self.maxMotionSamples else { return }
        let u = f.userAcceleration, g = f.gravity, r = f.rotationRate
        motionRows.append(String(format: "%.5f,%.5f,%.5f,%.5f,%.5f,%.5f,%.5f,%.5f,%.5f,%.5f,%.5f",
                                 f.t, u.x, u.y, u.z, g.x, g.y, g.z, a, r.x, r.y, r.z))
    }

    mutating func recordRaw(_ f: RawAccelFrame, verticalAccel a: Double?) {
        guard rawRows.count < Self.maxRawSamples else { return }
        let r = f.acceleration
        rawRows.append(String(format: "%.6f,%.5f,%.5f,%.5f,", f.t, r.x, r.y, r.z) + (a.map { String(format: "%.5f", $0) } ?? ""))
    }

    static var rootFolder: URL {
        URL.documentsDirectory.appending(path: "Debug", directoryHint: .isDirectory)
    }

    /// Most recent dump folder, if any.
    static func latestDump() -> URL? {
        let fm = FileManager.default
        guard let items = try? fm.contentsOfDirectory(at: rootFolder, includingPropertiesForKeys: nil) else { return nil }
        return items.filter { $0.lastPathComponent.hasPrefix("set-") }.max { $0.lastPathComponent < $1.lastPathComponent }
    }

    /// Writes the dump and prunes old ones (keeps the last 10). Returns the folder.
    func write() throws -> URL {
        let fm = FileManager.default
        let stamp = Self.stampFormatter.string(from: metadata.setStart)
        let suffix = metadata.segment == 1 ? "" : "-part\(metadata.segment)"
        let folder = Self.rootFolder.appending(path: "set-\(stamp)\(suffix)", directoryHint: .isDirectory)
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)

        func put(_ name: String, header: String, rows: [String]) throws {
            let text = ([header] + rows).joined(separator: "\n") + "\n"
            try text.write(to: folder.appending(path: name), atomically: true, encoding: .utf8)
        }

        try put("motion200.csv", header: "t,ua_x,ua_y,ua_z,g_x,g_y,g_z,a_up_mps2,rr_x,rr_y,rr_z", rows: motionRows)
        try put("accel800.csv", header: "t,raw_x,raw_y,raw_z,a_up_mps2", rows: rawRows)

        var eventRows: [String] = []
        var repRows: [String] = []
        for e in events {
            switch e {
            case .segmentStart(let t): eventRows.append(String(format: "segment_start,%.5f", t))
            case .segmentEnd(let t): eventRows.append(String(format: "segment_end,%.5f", t))
            case .rep(let r):
                eventRows.append(String(format: "rep_bottom,%.5f", r.bottomTime))
                eventRows.append(String(format: "rep_top,%.5f", r.topTime))
                repRows.append(String(format: "%d,%@,%.5f,%.5f,%.4f,%.4f,%.4f,%.3f,%.3f",
                                      r.index, r.eccentricStart.map { String(format: "%.5f", $0) } ?? "",
                                      r.bottomTime, r.topTime, r.meanConcentricVelocity,
                                      r.peakConcentricVelocity, r.concentricDisplacement,
                                      r.concentricDuration, r.repDuration))
            }
        }
        try put("events.csv", header: "event,t", rows: eventRows)
        try put("reps.csv", header: "rep,eccentric_start,bottom,top,mcv_mps,peak_mps,displacement_m,concentric_s,rep_s",
                rows: repRows)

        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        enc.dateEncodingStrategy = .iso8601
        struct Meta: Codable { var metadata: Metadata; var detectorConfig: RepDetectorConfig }
        try enc.encode(Meta(metadata: metadata, detectorConfig: config)).write(to: folder.appending(path: "meta.json"))

        prune(keep: 10)
        return folder
    }

    private func prune(keep: Int) {
        let fm = FileManager.default
        guard let items = try? fm.contentsOfDirectory(at: Self.rootFolder, includingPropertiesForKeys: nil) else { return }
        let dumps = items.filter { $0.lastPathComponent.hasPrefix("set-") }.sorted { $0.lastPathComponent > $1.lastPathComponent }
        for old in dumps.dropFirst(keep) { try? fm.removeItem(at: old) }
    }

    private static let stampFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyyMMdd-HHmmss"
        return f
    }()
}
