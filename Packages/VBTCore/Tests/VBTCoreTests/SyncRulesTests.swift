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

    @Test func echoedDeletionsKeepTheirFirstDateAndAgeOut() {
        let id = UUID()
        var t = Tombstones()
        t.record([id], at: t0)
        // The other device sends it back on every full-history resend, without a date (old build)…
        t.record([id], at: t0.addingTimeInterval(100 * 24 * 3600))
        // …or with a later one.
        t.record([id], dates: [t0.addingTimeInterval(3600)], at: t0.addingTimeInterval(170 * 24 * 3600))
        #expect(t.dates(for: [id]) == [t0])
        t.prune(now: t0.addingTimeInterval(Tombstones.maxAge + 1))
        #expect(!t.contains(id))
    }

    @Test func receivedDeletionsKeepTheSendersDate() {
        let a = UUID(), b = UUID()
        let now = t0.addingTimeInterval(10 * 24 * 3600)
        var t = Tombstones()
        t.record([a, b], dates: [t0, now.addingTimeInterval(3600)], at: now)
        // b's date is in our future (clock skew): clamped to now.
        #expect(t.dates(for: [a, b]) == [t0, now])
        // Dates that don't line up are ignored rather than misapplied.
        let c = UUID()
        t.record([c], dates: [t0, t0], at: now)
        #expect(t.dates(for: [c]) == [now])
    }

    @Test func deletionMessagesCarryDatesAndAcceptPlainIDs() throws {
        let ids = [UUID(), UUID()]
        let dates = [t0, t0.addingTimeInterval(60)]
        let info = SyncProtocol.deletionInfo(ids: ids, dates: dates)
        let got = try #require(SyncProtocol.deletions(in: info))
        #expect(got.ids == ids)
        #expect(got.dates == dates)
        // An older build sends only the ids.
        let plain: [String: Any] = [SyncProtocol.deletedKey: try #require(SyncProtocol.encode(ids))]
        let old = try #require(SyncProtocol.deletions(in: plain))
        #expect(old.ids == ids)
        #expect(old.dates == nil)
        #expect(SyncProtocol.deletions(in: [:]) == nil)
    }

    // MARK: Last rep was max

    @Test func spottedEditFromAnOlderCopyIsIgnored() {
        #expect(!EditSync.incomingWins(localEditedAt: t0, incomingEditedAt: nil))
        #expect(EditSync.incomingWins(localEditedAt: nil, incomingEditedAt: nil))
        #expect(EditSync.incomingWins(localEditedAt: t0, incomingEditedAt: t0.addingTimeInterval(1)))
        #expect(!EditSync.incomingWins(localEditedAt: t0, incomingEditedAt: t0.addingTimeInterval(-1)))
    }

    @Test func exerciseEditRoundTripsAndOlderCopiesDecode() throws {
        let r = SetRecord(date: t0, weightLb: 55, reps: 8, exercise: .curlOneArm, exerciseEditedAt: t0)
        let data = try #require(SyncProtocol.encode([r]))
        let back = try #require(SyncProtocol.decode([SetRecord].self, from: data)).first
        #expect(back?.exercise == .curlOneArm)
        #expect(back?.exerciseEditedAt == t0)
        // A copy from before the field existed: never edited.
        var dict = try #require(try JSONSerialization.jsonObject(with: SyncProtocol.encode(r)!) as? [String: Any])
        dict["exerciseEditedAt"] = nil
        let old = SyncProtocol.decode(SetRecord.self, from: try JSONSerialization.data(withJSONObject: dict))
        #expect(old?.exerciseEditedAt == nil)
        // The watch resending its unedited copy must not undo a lift change made on the phone.
        #expect(!EditSync.incomingWins(localEditedAt: t0, incomingEditedAt: nil))
    }

    @Test func spottedEditTimeRoundTrips() throws {
        let r = SetRecord(date: t0, weightLb: 225, reps: 4, spottedReps: 1, spottedEditedAt: t0)
        let data = try #require(SyncProtocol.encode([r]))
        let back = try #require(SyncProtocol.decode([SetRecord].self, from: data))
        #expect(back.first?.spottedEditedAt == t0)
    }

    @Test func lastRepWasMaxNewerEditWins() {
        let r = LastRepWasMaxSync.merge(local: true, localEditedAt: t0,
                                        incoming: false, incomingEditedAt: t0.addingTimeInterval(1))
        #expect(r.value == false && r.editedAt == t0.addingTimeInterval(1))
        let k = LastRepWasMaxSync.merge(local: true, localEditedAt: t0,
                                        incoming: false, incomingEditedAt: t0.addingTimeInterval(-1))
        #expect(k.value == true && k.editedAt == t0)
        // Same-second edits: the copy arriving later is the later edit.
        let tie = LastRepWasMaxSync.merge(local: true, localEditedAt: t0, incoming: false, incomingEditedAt: t0)
        #expect(tie.value == false)
    }

    @Test func lastRepWasMaxUntimedCopyNeverOverridesAnEdit() {
        // The watch's resend (never edited there) must not clear the phone's edit.
        let r = LastRepWasMaxSync.merge(local: true, localEditedAt: t0, incoming: false, incomingEditedAt: nil)
        #expect(r.value == true && r.editedAt == t0)
        // Nobody edited it: take the incoming copy.
        let n = LastRepWasMaxSync.merge(local: false, localEditedAt: nil, incoming: true, incomingEditedAt: nil)
        #expect(n.value == true && n.editedAt == nil)
        // An edit reaching a device that never had one applies.
        let e = LastRepWasMaxSync.merge(local: false, localEditedAt: nil, incoming: true, incomingEditedAt: t0)
        #expect(e.value == true && e.editedAt == t0)
    }

    @Test func lastRepWasMaxUnknownKeepsLocal() throws {
        let r = LastRepWasMaxSync.merge(local: true, localEditedAt: nil, incoming: nil, incomingEditedAt: nil)
        #expect(r.value == true)
        // A record from an older build decodes as "unknown", not false.
        let old = #"{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","date":"2026-11-27T14:58:51Z","weightLb":90,"reps":8}"#
        let rec = try #require(SyncProtocol.decode(SetRecord.self, from: Data(old.utf8)))
        #expect(rec.lastRepWasMaxIfKnown == nil)
        #expect(rec.lastRepWasMaxEditedAt == nil)
        // The edit time round-trips.
        let edited = SetRecord(date: t0, weightLb: 225, reps: 3, lastRepWasMax: true, lastRepWasMaxEditedAt: t0)
        let back = try #require(SyncProtocol.encode(edited).flatMap { SyncProtocol.decode(SetRecord.self, from: $0) })
        #expect(back.lastRepWasMaxIfKnown == true)
        #expect(back.lastRepWasMaxEditedAt == t0)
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

    @Test func repeatedIdleMessagesKeepOriginalRestDeadline() throws {
        let id = UUID()
        let running = LiveSetState(phase: .running, weightLb: 135, setID: id)
        let idle = LiveSetState(phase: .idle, weightLb: 135, repCount: 5,
                                sentAt: t0.addingTimeInterval(600), setID: id, restStartedAt: t0)
        let data = try #require(SyncProtocol.encode(idle))
        let received = try #require(SyncProtocol.decode(LiveSetState.self, from: data))
        let snapshot = try #require(LiveStateFilter.finished(running, idle: received))
        #expect(!snapshot.restExpired(at: t0.addingTimeInterval(599)))
        #expect(snapshot.restExpired(at: t0.addingTimeInterval(600)))
        #expect(snapshot.workoutEndedAt == nil)
        var next = snapshot
        next.phase = .running
        #expect(!next.restExpired(at: t0.addingTimeInterval(700)))
        let legacy = LiveSetState(phase: .idle, weightLb: 135)
        #expect(!legacy.restExpired())
    }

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
