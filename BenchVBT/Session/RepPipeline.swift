import Foundation
import VBTCore

/// Owns the detector and the debug recorder. Called from the sensor delivery threads
/// (one per stream), so everything is behind a lock; only finished reps go to the UI.
final class RepPipeline: @unchecked Sendable {
    private let lock = NSLock()
    private let detector: RepDetector
    /// Single-joint lifts: the gyro detector does the counting instead.
    private let arcDetector: ArcRepDetector?
    private var latestGravity: Vec3?
    private var recorder: DebugRecorder?

    init(config: RepDetectorConfig, arcConfig: ArcDetectorConfig? = nil, recordDebug: Bool, metadata: DebugRecorder.Metadata) {
        detector = RepDetector(config: config)
        arcDetector = arcConfig.map { ArcRepDetector(config: $0) }
        recorder = recordDebug ? DebugRecorder(metadata: metadata, config: config) : nil
    }

    /// Returns reps completed by these frames.
    func ingest(_ frames: [MotionFrame]) -> [RepResult] {
        lock.withLock {
            var out: [RepResult] = []
            for f in frames {
                let a = VerticalProjection.upwardAcceleration(userAcceleration: f.userAcceleration, gravity: f.gravity)
                latestGravity = f.gravity
                recorder?.recordMotion(f, verticalAccel: a)
                if let arc = arcDetector {
                    out += arc.process(ArcSample(t: f.t, rotationRate: f.rotationRate, a: a))
                } else {
                    out += detector.process(MotionSample(t: f.t, a: a, gravity: f.gravity))
                }
            }
            return out
        }
    }

    func ingestRaw(_ frames: [RawAccelFrame]) {
        lock.withLock {
            guard recorder != nil else { return }
            for f in frames {
                let a = latestGravity.map {
                    VerticalProjection.upwardAcceleration(rawAcceleration: f.acceleration, gravity: $0)
                }
                recorder?.recordRaw(f, verticalAccel: a)
            }
        }
    }

    /// Flush the detector. Returns every rep in the set (authoritative list for saving)
    /// plus the debug recorder, if any.
    func finish() -> (allReps: [RepResult], flushed: [RepResult], recorder: DebugRecorder?) {
        lock.withLock {
            if let arc = arcDetector {
                let flushed = arc.flush()
                recorder?.events = arc.events
                let r = recorder
                recorder = nil
                return (arc.reps, flushed, r)
            }
            let flushed = detector.flush()
            recorder?.events = detector.events
            let r = recorder
            recorder = nil
            return (detector.reps, flushed, r)
        }
    }
}
