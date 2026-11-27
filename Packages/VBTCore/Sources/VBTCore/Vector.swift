import Foundation

/// Standard gravity, m/s².
public let standardGravity = 9.80665

/// Minimal 3-vector so the core math has no CoreMotion dependency.
public struct Vec3: Sendable, Equatable, Codable {
    public var x: Double
    public var y: Double
    public var z: Double

    public init(_ x: Double, _ y: Double, _ z: Double) {
        self.x = x; self.y = y; self.z = z
    }

    public static func - (l: Vec3, r: Vec3) -> Vec3 { Vec3(l.x - r.x, l.y - r.y, l.z - r.z) }
    public var unit: Vec3 { let n = norm; return n > 1e-9 ? Vec3(x / n, y / n, z / n) : self }
    /// Angle to another vector, degrees.
    public func angle(to o: Vec3) -> Double {
        let c = unit.dot(o.unit)
        return acos(min(1, max(-1, c))) * 180 / .pi
    }
    public func dot(_ o: Vec3) -> Double { x * o.x + y * o.y + z * o.z }
    public var norm: Double { dot(self).squareRoot() }
}

public enum VerticalProjection {
    /// Upward acceleration in m/s² (positive = accelerating toward the ceiling).
    ///
    /// CoreMotion convention: `gravity` points toward the earth and both vectors are in g in
    /// the device frame — but CoreMotion reports acceleration with the opposite sign to
    /// the physical acceleration (a device at rest reads −1 g along "up"). So accelerating
    /// the device *upward* gives a user acceleration pointing *along* gravity, and the
    /// projection onto ĝ is the upward component as-is.
    /// (Verified on real bench data: every rep starts with a negative spike — the bar
    /// accelerating down out of lockout.)
    public static func upwardAcceleration(userAcceleration ua: Vec3, gravity g: Vec3) -> Double {
        let n = g.norm
        guard n > 1e-6 else { return 0 }
        return ua.dot(g) / n * standardGravity
    }

    /// Same, for a raw accelerometer sample (which includes gravity: raw = gravity + userAccel).
    /// Uses the most recent device-motion gravity estimate to remove gravity.
    public static func upwardAcceleration(rawAcceleration raw: Vec3, gravity g: Vec3) -> Double {
        upwardAcceleration(userAcceleration: raw - g, gravity: g)
    }
}
