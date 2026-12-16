import Foundation

/// The lifts BenchVBT can track. The watch measures the wrist, so it only works when the
/// hand moves with the load (no pull-ups or leg press). Multi-joint lifts use vertical
/// acceleration (rows only when the hand moves vertically: bent-over or one-arm, not seated
/// cable); single-joint lifts (curls) use the gyroscope — see `arcConfig`.
public enum Exercise: String, Codable, CaseIterable, Sendable, Identifiable {
    case benchPress = "bench"
    case squat
    case overheadPress = "ohp"
    case deadlift
    case latPulldown = "pulldown"
    case tricepsPushdown = "pushdown"
    case row
    case tBarRow = "tbar-row"
    case curl
    /// Curls done one arm at a time (the watch arm is the one tracked). Its own lift so its
    /// 1RM, PRs and trends aren't mixed with two-arm curls: the weight is what one arm moved.
    case curlOneArm = "curl-1arm"

    public var id: String { rawValue }

    /// Unknown or missing values (older builds) fall back to bench.
    public init(stored: String?) { self = stored.flatMap(Exercise.init(rawValue:)) ?? .benchPress }

    public var name: String {
        switch self {
        case .benchPress: "Bench Press"
        case .squat: "Squat"
        case .overheadPress: "Overhead Press"
        case .deadlift: "Deadlift"
        case .latPulldown: "Lat Pulldown"
        case .tricepsPushdown: "Triceps Pushdown"
        case .row: "Row (Barbell / DB)"
        case .tBarRow: "T-Bar Row"
        case .curl: "Curl (Preacher / EZ)"
        case .curlOneArm: "One-Arm Curl"
        }
    }

    public var shortName: String {
        switch self {
        case .benchPress: "Bench"
        case .squat: "Squat"
        case .overheadPress: "OHP"
        case .deadlift: "Deadlift"
        case .latPulldown: "Pulldown"
        case .tricepsPushdown: "Pushdown"
        case .row: "Row"
        case .tBarRow: "T-Bar Row"
        case .curl: "Curl"
        case .curlOneArm: "1-Arm Curl"
        }
    }

    /// Bench is calibrated on real sets; the others are tuned on synthetic traces only.
    public var isBeta: Bool { self != .benchPress }

    /// Whether the watch buzzes when the set reaches the velocity-loss target. Off where single-rep
    /// speeds aren't steady enough yet: on a real 8-rep overhead press set they jumped between
    /// 0.13 and 0.33 m/s with no fatigue trend, so the buzz fired at rep 3–4. Speed and drop % are
    /// still shown for every lift.
    public var hasVelocityTargetBuzz: Bool { self == .benchPress || self == .squat }

    /// Approximate minimum velocity threshold (m/s) from the VBT literature — the bar speed of
    /// a true last rep. Individual values vary; these are starting points.
    public var defaultMVT: Double {
        switch self {
        case .benchPress: 0.17
        case .squat: 0.30
        case .overheadPress: 0.19
        case .deadlift: 0.14
        case .latPulldown: 0.45
        case .tricepsPushdown: 0.25 // Placeholder only. Use reps alone for estimates.
        // Prone bench pull MVT is ~0.50 m/s (Sánchez-Medina 2014); bent-over rows are similar.
        case .row, .tBarRow: 0.50
        // No established curl MVT; speeds are an estimate from elbow angle × limb length.
        case .curl, .curlOneArm: 0.25
        }
    }

    public var defaultWeightLb: Double {
        switch self {
        case .benchPress: 225
        case .squat: 225
        case .overheadPress: 95
        case .deadlift: 275
        case .latPulldown: 120
        case .tricepsPushdown: 40
        case .row: 135
        case .tBarRow: 90
        case .curl: 65
        case .curlOneArm: 30
        }
    }

    public var minWeightLb: Double {
        switch self {
        case .curlOneArm, .tricepsPushdown: 5
        case .latPulldown, .row, .tBarRow, .curl: 10
        default: 45
        }
    }

    // MARK: One arm / two arms

    /// The one-arm version of this lift, if it has one (shown as a "1 arm" switch, not a
    /// separate lift in the pickers).
    public var oneArmVariant: Exercise? { self == .curl ? .curlOneArm : nil }

    /// The two-arm lift this one-arm lift is a version of.
    public var twoArmVariant: Exercise? { self == .curlOneArm ? .curl : nil }

    public var isOneArm: Bool { twoArmVariant != nil }

    /// The lift as it's listed in a lift picker: one-arm versions fold into their two-arm lift.
    public var pickerLift: Exercise { twoArmVariant ?? self }

    /// Lifts for a picker. One-arm versions are chosen with the arms switch instead.
    public static var pickerCases: [Exercise] { allCases.filter { !$0.isOneArm } }

    /// This lift (or its other-arms version) done with one arm or both.
    public func withOneArm(_ oneArm: Bool) -> Exercise {
        let base = pickerLift
        return oneArm ? (base.oneArmVariant ?? base) : base
    }

    /// Single-joint lifts are tracked with the gyroscope (angle around the elbow) instead of
    /// integrating vertical acceleration. nil = the vertical detector.
    public var arcConfig: ArcDetectorConfig? {
        switch self {
        case .curl, .curlOneArm: ArcDetectorConfig()
        default: nil
        }
    }

    /// One-line cue shown before the set.
    public var setupCue: String {
        switch self {
        case .benchPress: "Hold still at lockout, then lower"
        case .squat: "Walk out, settle, then descend"
        case .overheadPress: "Settle at the shoulders, then press"
        case .deadlift: "Set your grip, settle, then pull"
        case .latPulldown: "Sit, settle with arms up, then pull"
        case .tricepsPushdown: "Settle at the top, press down, then return"
        case .row: "Hinge over, settle with arms hanging, then row"
        case .tBarRow: "Hinge over the bar, settle with arms hanging, then row"
        case .curl: "Watch on a curling arm. Settle, then curl"
        case .curlOneArm: "Curl with the watch arm. Settle, then curl"
        }
    }

    public var detectorConfig: RepDetectorConfig {
        var c = RepDetectorConfig()
        switch self {
        case .benchPress:
            // Tremor can go quiet for several seconds during a grinding press. The
            // normal lockout check still closes a completed rep after 0.3 s.
            c.longStillDuration = 6
            c.maxLockoutChangeDegrees = 75
        case .squat:
            // Hands ride on the bar on your back: bigger range, slower descents, and the
            // torso lean rotates the wrist more than a bench does. Walk-outs and re-racks
            // move the bar only a few centimetres.
            c.minConcentricDisplacement = 0.20
            c.minEccentricDisplacement = 0.12
            c.maxWristRotationDegrees = 60
        case .overheadPress:
            c.retryAfterSetup = true
            c.concentricFirst = true
            c.minConcentricDisplacement = 0.15
        case .deadlift:
            c.concentricFirst = true
            c.minConcentricDisplacement = 0.20
            c.minEccentricDisplacement = 0.12
            c.maxWristRotationDegrees = 50
        case .latPulldown:
            c.invertVertical = true
            c.concentricFirst = true
            // Real pulls cover 0.36–1.1 m. Settling under the thigh pad before rep 1 reads as a
            // short 0.15–0.25 m pull and was counted as an extra rep (2026-11-30 gym test).
            c.minConcentricDisplacement = 0.30
            c.maxWristRotationDegrees = 50
        case .tricepsPushdown:
            // Vertical machine handles only. Wait for the return to count a press.
            // Provisional ranges until we have recorded pushdown sets.
            c.invertVertical = true
            c.concentricFirst = true
            c.minConcentricDisplacement = 0.15
            c.maxWristRotationDegrees = 60
        case .row, .tBarRow:
            // Bent-over barbell, one-arm dumbbell or T-bar (landmine or chest-supported) row: the
            // hand rises on the pull. Seated cable rows move horizontally and can't be tracked
            // this way. T-bar pulls are shorter (~0.25–0.4 m), still well above the floor here.
            c.concentricFirst = true
            c.minConcentricDisplacement = 0.12
            c.minEccentricDisplacement = 0.08
            c.maxWristRotationDegrees = 60
        case .curl, .curlOneArm:
            break // tracked by `arcConfig`
        }
        return c
    }
}
