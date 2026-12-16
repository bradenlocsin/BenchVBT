import Foundation

/// Target events refer to raw detection numbers even if a lifter corrects the set later.
public struct TargetEvent: Codable, Hashable, Sendable {
    public var enabled: Bool
    public var firstRep: Int?
    public var hapticRep: Int?
    /// Wall-clock seconds, including fractions. A request does not prove delivery.
    public var requestedAtSeconds: Double?
    public var isEstimate: Bool

    public init(enabled: Bool, firstRep: Int? = nil, hapticRep: Int? = nil,
                requestedAtSeconds: Double? = nil, isEstimate: Bool = false) {
        self.enabled = enabled
        self.firstRep = enabled ? firstRep : nil
        self.hapticRep = enabled ? hapticRep : nil
        self.requestedAtSeconds = enabled ? requestedAtSeconds : nil
        self.isEstimate = isEstimate
    }

    public static func replay(_ speeds: [Double], threshold: Double?, exercise: Exercise) -> Self {
        guard exercise.hasVelocityTargetBuzz, let threshold else { return Self(enabled: false) }
        var tracker = SetVelocityTracker(thresholdPercent: threshold)
        for speed in speeds { _ = tracker.add(mcv: speed) }
        return Self(enabled: true, firstRep: tracker.firstCrossing, isEstimate: true)
    }
}

public struct DetectionTiming: Codable, Hashable, Sendable {
    public enum Delivery: String, Codable, Sendable { case live, sensorSwitch, endSet }
    public var eccentricStart: Double?
    public var bottom: Double
    public var top: Double
    public var travel: Double
    public var delivery: Delivery
    public var receivedAtSeconds: Double
}

public struct SetMeasurement: Codable, Hashable, Sendable {
    public var build: String
    public var exercise: Exercise
    public var sources: [String]
    public var target: TargetEvent
    public var detections: [DetectionTiming]
    /// Legacy wire key. Add to sample times for Unix time. New Watch captures use set start as zero.
    public var bootReferenceSeconds: Double

    public init(build: String, exercise: Exercise, sources: [String], target: TargetEvent,
                detections: [DetectionTiming], bootReferenceSeconds: Double) {
        self.build = build
        self.exercise = exercise
        self.sources = sources
        self.target = target
        self.detections = detections
        self.bootReferenceSeconds = bootReferenceSeconds
    }
}

extension SetRecord {
    public var targetEvent: TargetEvent {
        guard exercise.hasVelocityTargetBuzz, !isManualEntry else { return TargetEvent(enabled: false) }
        return measurement?.target ?? .replay(repMCVs, threshold: thresholdPercent, exercise: exercise)
    }

    /// Withhold a change until the lifter has checked it. Never change counts by heuristic.
    public var mayHaveShortLastRep: Bool {
        guard exercise == .benchPress, edits == nil, spottedReps == 0,
              let last = measurement?.detections.last else { return false }
        return last.travel > 0 && last.travel < 0.20
    }
}

/// Accumulates authoritative snapshots from one sensor pipeline at a time. Each callback
/// carries that pipeline's full rep list, so batched and out-of-order callbacks are safe.
public struct SetTimeline: Sendable {
    public private(set) var tracker: SetVelocityTracker
    public private(set) var reps: [RepResult] = []
    public private(set) var measurement: SetMeasurement
    public private(set) var generation = 0
    private var consumed = 0

    public init(exercise: Exercise, threshold: Double, build: String, bootReference: Date) {
        tracker = SetVelocityTracker(thresholdPercent: threshold)
        measurement = SetMeasurement(build: build, exercise: exercise, sources: [],
                                     target: TargetEvent(enabled: exercise.hasVelocityTargetBuzz),
                                     detections: [], bootReferenceSeconds: bootReference.timeIntervalSince1970)
    }

    public mutating func beginStream(_ source: String) {
        generation += 1
        consumed = 0
        measurement.sources.append(source)
    }

    @discardableResult
    public mutating func accept(_ snapshot: [RepResult], generation stream: Int,
                                delivery: DetectionTiming.Delivery, at date: Date = .now) -> [RepFeedback] {
        guard stream == generation, snapshot.count > consumed else { return [] }
        var events: [RepFeedback] = []
        for var rep in snapshot.dropFirst(consumed) {
            rep.index = reps.count + 1
            reps.append(rep)
            measurement.detections.append(DetectionTiming(
                eccentricStart: rep.eccentricStart, bottom: rep.bottomTime, top: rep.topTime,
                travel: rep.concentricDisplacement, delivery: delivery,
                receivedAtSeconds: date.timeIntervalSince1970))
            var event = tracker.add(mcv: rep.meanConcentricVelocity)
            if !measurement.target.enabled { event.rackIt = false; event.firstRackIt = false }
            if event.firstRackIt { measurement.target.firstRep = event.repCount }
            events.append(event)
        }
        consumed = snapshot.count
        return events
    }

    public mutating func requestedHaptic(for event: RepFeedback, at date: Date = .now) {
        guard measurement.target.enabled, event.rackIt, measurement.target.hapticRep == nil,
              measurement.detections.indices.contains(event.repCount - 1),
              measurement.detections[event.repCount - 1].delivery == .live else { return }
        measurement.target.hapticRep = event.repCount
        measurement.target.requestedAtSeconds = date.timeIntervalSince1970
    }

    public func record(id: UUID, date: Date, weightLb: Double) -> SetRecord {
        SetRecord(id: id, date: date, weightLb: weightLb, reps: reps.count, repMCVs: tracker.mcvs,
                  repPeakVelocities: reps.map(\.peakConcentricVelocity), repDurations: reps.map(\.repDuration),
                  bestMCV: tracker.bestMCV, velocityLossPercent: tracker.velocityLossPercent,
                  thresholdPercent: measurement.target.enabled ? tracker.thresholdPercent : nil,
                  exercise: measurement.exercise, measurement: measurement)
    }
}
