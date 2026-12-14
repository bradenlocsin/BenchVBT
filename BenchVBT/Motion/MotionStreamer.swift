import CoreMotion
import Foundation
import VBTCore

/// Device-motion frame: gravity-removed user acceleration + gravity, both in g, device frame.
struct MotionFrame: Sendable {
    var t: Double
    var userAcceleration: Vec3
    var gravity: Vec3
    /// Gyroscope, rad/s, device frame (bias-corrected by device motion).
    var rotationRate: Vec3
}

/// Raw accelerometer frame (includes gravity), in g.
struct RawAccelFrame: Sendable {
    var t: Double
    var acceleration: Vec3
}

enum MotionSourceKind: String, Sendable {
    case batched = "200 Hz"
    case legacy = "100 Hz"

    var nominalMotionRate: Double { self == .batched ? 200 : 100 }
}

protocol MotionStreamer: AnyObject {
    var kind: MotionSourceKind { get }
    /// Callbacks are invoked serially per stream, off the main thread.
    func start(captureRaw: Bool, onMotion: @escaping @Sendable ([MotionFrame]) -> Void,
               onRaw: @escaping @Sendable ([RawAccelFrame]) -> Void,
               onFailure: @escaping @Sendable (Error) -> Void)
    func stop()
}

private extension CMAcceleration {
    var vec: Vec3 { Vec3(x, y, z) }
}

private extension CMRotationRate {
    var vec: Vec3 { Vec3(x, y, z) }
}

/// 800 Hz accelerometer + 200 Hz device motion. Requires a running HKWorkoutSession and
/// Apple Watch Series 8 / Ultra or later.
final class BatchedMotionStreamer: MotionStreamer {
    static var isAvailable: Bool { CMBatchedSensorManager.isDeviceMotionSupported }

    let kind: MotionSourceKind = .batched
    private let manager = CMBatchedSensorManager()
    private var tasks: [Task<Void, Never>] = []

    func start(captureRaw: Bool, onMotion: @escaping @Sendable ([MotionFrame]) -> Void,
               onRaw: @escaping @Sendable ([RawAccelFrame]) -> Void,
               onFailure: @escaping @Sendable (Error) -> Void) {
        // CMBatchedSensorManager isn't marked Sendable, but its update sequences are meant to be
        // consumed from another task while `stop()` ends them, which is all we do with it there.
        nonisolated(unsafe) let manager = self.manager
        tasks.append(Task.detached(priority: .userInitiated) {
            do {
                for try await batch in manager.deviceMotionUpdates() {
                    if Task.isCancelled { break }
                    onMotion(batch.map {
                        MotionFrame(t: $0.timestamp, userAcceleration: $0.userAcceleration.vec, gravity: $0.gravity.vec,
                                    rotationRate: $0.rotationRate.vec)
                    })
                }
            } catch {
                if !Task.isCancelled { onFailure(error) }
            }
        })
        if captureRaw && CMBatchedSensorManager.isAccelerometerSupported {
            tasks.append(Task.detached(priority: .userInitiated) {
                do {
                    for try await batch in manager.accelerometerUpdates() {
                        if Task.isCancelled { break }
                        onRaw(batch.map { RawAccelFrame(t: $0.timestamp, acceleration: $0.acceleration.vec) })
                    }
                } catch {
                    // Raw 800 Hz is only used for debug dumps; device motion drives detection.
                }
            })
        }
    }

    func stop() {
        tasks.forEach { $0.cancel() }
        tasks.removeAll()
        manager.stopDeviceMotionUpdates()
        manager.stopAccelerometerUpdates()
    }
}

/// Fallback: classic CMMotionManager device motion at 100 Hz.
final class LegacyMotionStreamer: MotionStreamer {
    let kind: MotionSourceKind = .legacy
    private let manager = CMMotionManager()
    private let queue: OperationQueue = {
        let q = OperationQueue()
        q.maxConcurrentOperationCount = 1
        q.qualityOfService = .userInitiated
        return q
    }()

    func start(captureRaw: Bool, onMotion: @escaping @Sendable ([MotionFrame]) -> Void,
               onRaw: @escaping @Sendable ([RawAccelFrame]) -> Void,
               onFailure: @escaping @Sendable (Error) -> Void) {
        guard manager.isDeviceMotionAvailable else {
            onFailure(NSError(domain: "BenchVBT", code: 1,
                              userInfo: [NSLocalizedDescriptionKey: "Device motion unavailable"]))
            return
        }
        manager.deviceMotionUpdateInterval = 1.0 / 100
        let buffer = QueueConfinedFrames()
        buffer.frames.reserveCapacity(10)
        manager.startDeviceMotionUpdates(to: queue) { motion, error in
            if let error { onFailure(error); return }
            guard let m = motion else { return }
            buffer.frames.append(MotionFrame(t: m.timestamp, userAcceleration: m.userAcceleration.vec,
                                             gravity: m.gravity.vec, rotationRate: m.rotationRate.vec))
            if buffer.frames.count >= 10 { // deliver ~10 Hz
                onMotion(buffer.frames)
                buffer.frames.removeAll(keepingCapacity: true)
            }
        }
        flushRemainder = {
            guard !buffer.frames.isEmpty else { return }
            onMotion(buffer.frames)
            buffer.frames.removeAll()
        }
    }

    /// Frames waiting to be delivered. Only touched by operations on `queue`, which is serial,
    /// so it never needs a lock; the box only exists so the flush closure can be `@Sendable`.
    private final class QueueConfinedFrames: @unchecked Sendable {
        var frames: [MotionFrame] = []
    }

    /// Delivers the last partial batch (up to 9 frames, ~90 ms) on the stream's queue.
    private var flushRemainder: (@Sendable () -> Void)?

    func stop() {
        manager.stopDeviceMotionUpdates()
        // Hand over the frames still buffered so the final lockout isn't cut short. Runs after
        // any handler calls already queued; `onMotion` never waits on the main thread, so
        // blocking here for it is brief and can't deadlock.
        if let flush = flushRemainder {
            flushRemainder = nil
            queue.addOperation(flush)
            queue.waitUntilAllOperationsAreFinished()
        }
    }
}
