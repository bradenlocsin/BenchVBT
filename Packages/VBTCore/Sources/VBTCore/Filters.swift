import Foundation

/// 2nd-order Butterworth low-pass (RBJ cookbook biquad), direct form I.
public struct BiquadLowPass: Sendable {
    private let b0, b1, b2, a1, a2: Double
    private var x1 = 0.0, x2 = 0.0, y1 = 0.0, y2 = 0.0

    public init(cutoffHz: Double, sampleRateHz: Double, q: Double = 1 / 2.0.squareRoot()) {
        let fc = min(cutoffHz, sampleRateHz * 0.45)
        let w0 = 2 * Double.pi * fc / sampleRateHz
        let cw = cos(w0)
        let alpha = sin(w0) / (2 * q)
        let a0 = 1 + alpha
        b0 = (1 - cw) / 2 / a0
        b1 = (1 - cw) / a0
        b2 = (1 - cw) / 2 / a0
        a1 = -2 * cw / a0
        a2 = (1 - alpha) / a0
    }

    /// Put the filter in steady state at `value` (avoids a start-up transient).
    public mutating func reset(to value: Double) {
        x1 = value; x2 = value; y1 = value; y2 = value
    }

    public mutating func process(_ x: Double) -> Double {
        let y = b0 * x + b1 * x1 + b2 * x2 - a1 * y1 - a2 * y2
        x2 = x1; x1 = x
        y2 = y1; y1 = y
        return y
    }

    /// Forward-backward (zero-phase) filtering of a finished buffer. Used for segment
    /// analysis so rep boundaries aren't shifted by filter group delay.
    public static func filtfilt(_ input: [Double], cutoffHz: Double, sampleRateHz: Double) -> [Double] {
        guard let first = input.first, let last = input.last else { return [] }
        var f = BiquadLowPass(cutoffHz: cutoffHz, sampleRateHz: sampleRateHz)
        f.reset(to: first)
        var fwd = input.map { f.process($0) }
        var b = BiquadLowPass(cutoffHz: cutoffHz, sampleRateHz: sampleRateHz)
        b.reset(to: fwd.last ?? last)
        for i in stride(from: fwd.count - 1, through: 0, by: -1) {
            fwd[i] = b.process(fwd[i])
        }
        return fwd
    }
}

enum Integrate {
    /// Trapezoidal cumulative integral, starting at 0.
    static func cumulative(_ y: ArraySlice<Double>, _ t: ArraySlice<Double>) -> [Double] {
        var out = [Double](repeating: 0, count: y.count)
        var acc = 0.0
        var prevY = y.first ?? 0
        var prevT = t.first ?? 0
        for (k, (yi, ti)) in zip(y, t).enumerated() {
            if k > 0 {
                acc += 0.5 * (yi + prevY) * (ti - prevT)
            }
            out[k] = acc
            prevY = yi; prevT = ti
        }
        return out
    }

    /// Remove a linear ramp so the series is 0 at both ends (zero-velocity update at both
    /// boundaries — assumes the true value is 0 at start and end).
    static func detrendToZeroEnds(_ v: inout [Double], _ t: ArraySlice<Double>) {
        guard v.count > 1, let t0 = t.first, let t1 = t.last, t1 > t0 else { return }
        let start = v[0], end = v[v.count - 1]
        for (k, ti) in t.enumerated() {
            let frac = (ti - t0) / (t1 - t0)
            v[k] -= start + (end - start) * frac
        }
    }

    static func trapz(_ y: [Double], _ t: ArraySlice<Double>) -> Double {
        cumulative(y[...], t).last ?? 0
    }
}
