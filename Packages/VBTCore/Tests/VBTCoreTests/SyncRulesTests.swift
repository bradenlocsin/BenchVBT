import Foundation
import Testing
@testable import VBTCore

@Suite("Sync rules")
struct SyncRulesTests {
    let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    // MARK: Tombstones

    @Test func tombstonedRecordsAreFilteredOut() {
        let kept = SetRecord(date: t0, weightLb: 135, reps: 5)
        let gone = SetRecord(date: t0, weightLb: 225, reps: 3)
        var t = Tombstones()
        t.record([gone.id], at: t0)
        #expect(t.filter([kept, gone]).map(\.id) == [kept.id])
        #expect(t.contains(gone.id))
        #expect(!t.contains(kept.id))
    }

    @Test func unsentDeletionsAreHandedOutOnce() {
        let a = UUID(), b = UUID()
        var t = Tombstones()
        t.record([a], at: t0, sent: true)
        t.record([b], at: t0, sent: false)
        #expect(t.takeUnsent() == [b])
        #expect(t.takeUnsent().isEmpty)
        #expect(t.ids == [a, b])
    }

    @Test func pruneDropsOldThenKeepsNewest() {
        var t = Tombstones()
        let old = UUID()
        t.record([old], at: t0.addingTimeInterval(-Tombstones.maxAge - 1), sent: false)
        let recent = (0..<5).map { _ in UUID() }
        for (i, id) in recent.enumerated() { t.record([id], at: t0.addingTimeInterval(Double(i))) }
        t.prune(now: t0, maxCount: 3)
        #expect(!t.contains(old))
        #expect(t.ids == Set(recent.suffix(3)))
        #expect(t.takeUnsent().isEmpty)  // the pruned unsent id went with it
    }

    @Test func roundTripsThroughJSON() throws {
        var t = Tombstones()
        t.record([UUID()], at: t0, sent: false)
        let back = try JSONDecoder().decode(Tombstones.self, from: JSONEncoder().encode(t))
        #expect(back == t)
    }

    // MARK: Threshold

    @Test func newerThresholdWins() {
        #expect(ThresholdSync.shouldApply(incomingAt: t0.addingTimeInterval(1), localAt: t0))
        #expect(!ThresholdSync.shouldApply(incomingAt: t0, localAt: t0))
        #expect(!ThresholdSync.shouldApply(incomingAt: t0.addingTimeInterval(-1), localAt: t0))
        #expect(ThresholdSync.shouldApply(incomingAt: t0, localAt: nil))
    }

    @Test func untimedThresholdOnlyAppliesWhenOursIsUntimedToo() {
        // The watch's own change must survive an older phone build's stale context.
        #expect(!ThresholdSync.shouldApply(incomingAt: nil, localAt: t0))
        #expect(ThresholdSync.shouldApply(incomingAt: nil, localAt: nil))
    }

    @Test func clampAndEcho() {
        #expect(ThresholdSync.clamp(5) == 15)
        #expect(ThresholdSync.clamp(55) == 40)
        #expect(ThresholdSync.clamp(25) == 25)
        #expect(!ThresholdSync.shouldSend(25, lastSynced: 25))
        #expect(ThresholdSync.shouldSend(26, lastSynced: 25))
        #expect(ThresholdSync.shouldSend(25, lastSynced: nil))
    }

    // MARK: Live state / start requests

    @Test func liveStateFilter() {
        let running = LiveSetState(phase: .running, weightLb: 225, sentAt: t0)
        let idle = LiveSetState(phase: .idle, weightLb: 225, sentAt: t0)
        #expect(LiveStateFilter.accept(running, now: t0.addingTimeInterval(10), lastSentAt: .distantPast))
        // Abandoned running set from the application context.
        #expect(!LiveStateFilter.accept(running, now: t0.addingTimeInterval(121), lastSentAt: .distantPast))
        // An old idle state is still fine (it just clears the card)…
        #expect(LiveStateFilter.accept(idle, now: t0.addingTimeInterval(1000), lastSentAt: .distantPast))
        // …but never one older than what's shown.
        #expect(!LiveStateFilter.accept(idle, now: t0, lastSentAt: t0.addingTimeInterval(1)))
        #expect(LiveStateFilter.accept(idle, now: t0, lastSentAt: t0))
    }

    @Test func startRequestFreshness() {
        #expect(StartRequest.shouldApply(requestedAt: t0, now: t0.addingTimeInterval(5), lastApplied: nil))
        #expect(!StartRequest.shouldApply(requestedAt: t0, now: t0.addingTimeInterval(5), lastApplied: t0))
        #expect(!StartRequest.shouldApply(requestedAt: t0, now: t0.addingTimeInterval(120), lastApplied: nil))
        #expect(StartRequest.isForThisLaunch(t0, now: t0.addingTimeInterval(29)))
        #expect(!StartRequest.isForThisLaunch(t0, now: t0.addingTimeInterval(30)))
        #expect(!StartRequest.isForThisLaunch(nil, now: t0))
        #expect(StartRequest.isPending(t0, now: t0.addingTimeInterval(119)))
        #expect(!StartRequest.isPending(t0, now: t0.addingTimeInterval(120)))
    }
}
