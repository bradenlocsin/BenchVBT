import Foundation
import Testing
@testable import VBTCore

@Suite("Spotted reps")
struct SpottedRepTests {
    private let set = SetRecord(date: .now, weightLb: 225, reps: 6,
                                repMCVs: [0.40, 0.42, 0.38, 0.33, 0.27, 0.12],
                                bestMCV: 0.42, velocityLossPercent: VelocityLoss.percent(best: 0.42, current: 0.12))

    @Test func markingLastRepSpotted() {
        let r = set.markingSpotted(1)
        #expect(r.reps == 5)
        #expect(r.spottedReps == 1)
        #expect(r.totalReps == 6)
        #expect(r.cleanMCVs == [0.40, 0.42, 0.38, 0.33, 0.27])
        #expect(r.spottedMCVs == [0.12])
        #expect(r.bestMCV == 0.42)
        #expect(abs((r.velocityLossPercent ?? 0) - VelocityLoss.percent(best: 0.42, current: 0.27)) < 1e-9)
        #expect(r.repMCVs.count == 6) // spotted rep data is kept
    }

    @Test func clearingRestoresOriginal() {
        let r = set.markingSpotted(2).markingSpotted(0)
        #expect(r.reps == 6 && r.spottedReps == 0)
        #expect(r.bestMCV == set.bestMCV)
        #expect(r.velocityLossPercent == set.velocityLossPercent)
    }

    @Test func clampsAndHandlesAllSpotted() {
        let r = set.markingSpotted(99)
        #expect(r.reps == 0 && r.spottedReps == 6)
        #expect(r.bestMCV == nil && r.velocityLossPercent == nil)
        #expect(r.firstRepMCV == nil)
    }

    @Test func manualSetHasNoVelocity() {
        let m = SetRecord(date: .now, weightLb: 225, reps: 5, isManualEntry: true).markingSpotted(1)
        #expect(m.reps == 4 && m.spottedReps == 1 && m.bestMCV == nil)
    }

    @Test func decodesOldRecordsWithoutField() throws {
        var json = try #require(SyncProtocol.encode(set))
        var dict = try #require(try JSONSerialization.jsonObject(with: json) as? [String: Any])
        dict.removeValue(forKey: "spottedReps")
        json = try JSONSerialization.data(withJSONObject: dict)
        let decoded = try #require(SyncProtocol.decode(SetRecord.self, from: json))
        #expect(decoded.spottedReps == 0 && decoded.reps == 6)
        // Round trip keeps the field.
        let again = SyncProtocol.decode(SetRecord.self, from: SyncProtocol.encode(set.markingSpotted(1))!)
        #expect(again?.spottedReps == 1)
    }
}
