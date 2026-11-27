import Foundation
@testable import VBTCore

/// Deterministic RNG so noisy tests are reproducible.
struct SplitMix64: RandomNumberGenerator {
    var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
    mutating func gaussian() -> Double {
        let u1 = max(Double.random(in: 0..<1, using: &self), 1e-12)
        let u2 = Double.random(in: 0..<1, using: &self)
        return (-2 * log(u1)).squareRoot() * cos(2 * .pi * u2)
    }
}

/// Builds a vertical-acceleration trace from a sequence of motion segments.
/// Each move uses a cosine velocity profile: x goes from 0 to Δ over T with
/// v = (Δ/2)(π/T) sin(πτ/T), a = (Δ/2)(π/T)² cos(πτ/T). True mean velocity = Δ/T,
/// true peak = πΔ/(2T).
struct TraceBuilder {
    enum Piece {
        case hold(Double)
        /// Move by `displacement` metres over `duration` seconds (negative = down).
        case move(displacement: Double, duration: Double)
        /// Accelerate to `velocity`, cruise for `cruise` s, decelerate (a grinder with a
        /// near-zero-acceleration middle). Total displacement is returned by the builder.
        case cruise(velocity: Double, ramp: Double, cruise: Double)
    }

    var rate: Double = 200
    var noiseSD: Double = 0
    var bias: Double = 0
    var seed: UInt64 = 42

    func build(_ pieces: [Piece]) -> [MotionSample] {
        var rng = SplitMix64(seed: seed)
        var out: [MotionSample] = []
        var t = 0.0
        let dt = 1 / rate
        func emit(_ a: Double) {
            let noise = noiseSD > 0 ? noiseSD * rng.gaussian() : 0
            out.append(MotionSample(t: t, a: a + bias + noise))
            t += dt
        }
        for p in pieces {
            switch p {
            case .hold(let d):
                for _ in 0..<Int((d * rate).rounded()) { emit(0) }
            case .move(let disp, let dur):
                let n = Int((dur * rate).rounded())
                for k in 0..<n {
                    let tau = Double(k) * dt
                    emit(disp / 2 * pow(.pi / dur, 2) * cos(.pi * tau / dur))
                }
            case .cruise(let vel, let ramp, let cruise):
                // Ramp up: v = vel * sin²-ish → use half-cosine accel lobes.
                let nr = Int((ramp * rate).rounded())
                for k in 0..<nr {
                    let tau = Double(k) * dt
                    emit(vel * .pi / (2 * ramp) * sin(.pi * tau / ramp))
                }
                for _ in 0..<Int((cruise * rate).rounded()) { emit(0) }
                for k in 0..<nr {
                    let tau = Double(k) * dt
                    emit(-vel * .pi / (2 * ramp) * sin(.pi * tau / ramp))
                }
            }
        }
        return out
    }

    /// A bench rep: lower `rom` over `down` s, optional pause, press over `up` s, hold at lockout.
    static func rep(rom: Double, down: Double, up: Double, pause: Double = 0, lockout: Double = 0.5) -> [Piece] {
        var p: [Piece] = [.move(displacement: -rom, duration: down)]
        if pause > 0 { p.append(.hold(pause)) }
        p.append(.move(displacement: rom, duration: up))
        if lockout > 0 { p.append(.hold(lockout)) }
        return p
    }
}
