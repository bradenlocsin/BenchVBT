import Foundation

/// One deliberately kept diagnostic. Each switch between sensor sources starts
/// its own CSV segment and a fresh detector, exactly as on the watch.
public struct MotionTrace: Codable, Sendable, Identifiable {
    public var set: SetRecord
    public var keptAt: Date
    public var segments: [String]
    public var notes: String
    public var id: UUID { self.set.id }
    public static let lifetime: TimeInterval = 7 * 86_400
    public var expiresAt: Date { keptAt.addingTimeInterval(Self.lifetime) }

    public init(set: SetRecord, keptAt: Date, segments: [String], notes: String) {
        self.set = set
        self.keptAt = keptAt
        self.segments = segments
        self.notes = notes
    }

    public func source(at index: Int) -> String? {
        guard let sources = self.set.measurement?.sources, sources.indices.contains(index) else { return nil }
        return sources[index]
    }
}

/// Loads a watch debug dump (`motion200.csv`) so real recordings can be replayed through
/// the detector on the Mac — for calibration and as regression tests.
public enum DebugTrace {
    /// Columns: t, ua_x, ua_y, ua_z, g_x, g_y, g_z[, a_up_mps2]. The vertical acceleration is
    /// recomputed from user acceleration + gravity with the current projection, so old dumps
    /// stay valid if the projection changes.
    public static func samples(csv text: String) -> [MotionSample] {
        var out: [MotionSample] = []
        var header: [String: Int] = [:]
        for line in text.split(whereSeparator: \.isNewline) {
            let cols = line.split(separator: ",", omittingEmptySubsequences: false).map(String.init)
            if header.isEmpty {
                for (i, c) in cols.enumerated() { header[c.trimmingCharacters(in: .whitespaces)] = i }
                continue
            }
            func v(_ k: String) -> Double? { header[k].flatMap { $0 < cols.count ? Double(cols[$0]) : nil } }
            guard let t = v("t"), let ux = v("ua_x"), let uy = v("ua_y"), let uz = v("ua_z"),
                  let gx = v("g_x"), let gy = v("g_y"), let gz = v("g_z") else { continue }
            let g = Vec3(gx, gy, gz)
            let a = VerticalProjection.upwardAcceleration(userAcceleration: Vec3(ux, uy, uz), gravity: g)
            out.append(MotionSample(t: t, a: a, gravity: g))
        }
        return out
    }

    /// Gyro samples for single-joint lifts (dumps from builds that record `rr_x…rr_z`).
    /// Empty for older dumps.
    public static func arcSamples(csv text: String) -> [ArcSample] {
        var out: [ArcSample] = []
        var header: [String: Int] = [:]
        for line in text.split(whereSeparator: \.isNewline) {
            let cols = line.split(separator: ",", omittingEmptySubsequences: false).map(String.init)
            if header.isEmpty {
                for (i, c) in cols.enumerated() { header[c.trimmingCharacters(in: .whitespaces)] = i }
                guard header["rr_x"] != nil else { return [] }
                continue
            }
            func v(_ k: String) -> Double? { header[k].flatMap { $0 < cols.count ? Double(cols[$0]) : nil } }
            guard let t = v("t"), let ux = v("ua_x"), let uy = v("ua_y"), let uz = v("ua_z"),
                  let gx = v("g_x"), let gy = v("g_y"), let gz = v("g_z"),
                  let rx = v("rr_x"), let ry = v("rr_y"), let rz = v("rr_z") else { continue }
            let a = VerticalProjection.upwardAcceleration(userAcceleration: Vec3(ux, uy, uz), gravity: Vec3(gx, gy, gz))
            out.append(ArcSample(t: t, rotationRate: Vec3(rx, ry, rz), a: a))
        }
        return out
    }

    public static func samples(contentsOf url: URL) throws -> [MotionSample] {
        samples(csv: try String(contentsOf: url, encoding: .utf8))
    }
}
