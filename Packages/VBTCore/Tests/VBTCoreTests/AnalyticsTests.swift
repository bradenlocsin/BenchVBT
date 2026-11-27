import Foundation
import Testing
@testable import VBTCore

@Suite("Analytics")
struct AnalyticsTests {
    @Test func epley() {
        #expect(OneRepMax.epley(weightLb: 225, reps: 1) == 225)
        #expect(abs(OneRepMax.epley(weightLb: 225, reps: 9) - 292.5) < 1e-9)
    }

    @Test func loadVelocityFitRecoversLine() throws {
        // v = 1.80 − 0.00627·w  → reaches 0.17 m/s at ~260 lb.
        let pts = [135.0, 185, 205, 225, 245].map { LoadVelocityPoint(weightLb: $0, mcv: 1.80 - 0.00627 * $0) }
        let p = try #require(LoadVelocityProfile.fit(pts))
        #expect(abs(p.slope + 0.00627) < 1e-9)
        #expect(abs(p.intercept - 1.80) < 1e-9)
        #expect(abs(p.r2 - 1) < 1e-9)
        #expect(abs(p.estimatedOneRepMax() - (1.80 - 0.17) / 0.00627) < 1e-6)
        #expect(p.weightRange == 135...245)
    }

    @Test func fitRejectsDegenerateData() {
        let sameLoad = (0..<5).map { LoadVelocityPoint(weightLb: 225, mcv: 0.4 + Double($0) * 0.01) }
        #expect(LoadVelocityProfile.fit(sameLoad) == nil)
        let tooFew = [LoadVelocityPoint(weightLb: 135, mcv: 0.9), LoadVelocityPoint(weightLb: 225, mcv: 0.4)]
        #expect(LoadVelocityProfile.fit(tooFew) == nil)
        let positive = [135.0, 185, 225].map { LoadVelocityPoint(weightLb: $0, mcv: 0.001 * $0) }
        #expect(LoadVelocityProfile.fit(positive) == nil)
    }

    @Test func profileFromSetsUsesBestMCVAndSkipsManual() throws {
        let sets = [
            SetRecord(date: .now, weightLb: 135, reps: 8, repMCVs: [0.9], bestMCV: 0.95),
            SetRecord(date: .now, weightLb: 185, reps: 5, repMCVs: [0.6], bestMCV: 0.65),
            SetRecord(date: .now, weightLb: 225, reps: 3, repMCVs: [0.4], bestMCV: 0.42),
            SetRecord(date: .now, weightLb: 225, reps: 9, isManualEntry: true),
        ]
        let p = try #require(LoadVelocityProfile.fit(sets: sets))
        #expect(p.pointCount == 3)
    }

    @Test func recordRoundTripsThroughSyncCoding() throws {
        let r = SetRecord(date: Date(timeIntervalSince1970: 1_790_000_000), weightLb: 225, reps: 5,
                          repMCVs: [0.45, 0.41], repPeakVelocities: [0.8, 0.7], repDurations: [2.1, 2.3],
                          bestMCV: 0.45, velocityLossPercent: 8.9, thresholdPercent: 20)
        let data = try #require(SyncProtocol.encode([r]))
        let back = try #require(SyncProtocol.decode([SetRecord].self, from: data))
        #expect(back == [r])
    }
}
