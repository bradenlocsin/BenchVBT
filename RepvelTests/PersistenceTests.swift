import SwiftData
import SwiftUI
import XCTest
import VBTCore
@testable import BenchVBTPhone

// Frozen 1.6 model. The test seeds a new temporary SQLite file and exercises the
// same automatic migration as an app upgrade on a phone with workout history.
private enum Legacy {
    @Model final class BenchSet {
        var uuid: UUID = UUID()
        var date: Date
        var exerciseRaw: String = Exercise.benchPress.rawValue
        var weightLb: Double
        var reps: Int
        var spottedReps: Int = 0
        var repMCVs: [Double]
        var repPeakVelocities: [Double]
        var repDurations: [Double]
        var bestMCV: Double?
        var velocityLossPercent: Double?
        var thresholdPercent: Double?
        var isManualEntry: Bool
        var lastRepWasMax: Bool = false
        var lastRepWasMaxEditedAt: Date? = nil
        var spottedEditedAt: Date? = nil
        var exerciseEditedAt: Date? = nil

        init(id: UUID) {
            uuid = id
            date = Date(timeIntervalSince1970: 1_800_000_000)
            weightLb = 240
            reps = 0
            spottedReps = 1
            repMCVs = [0.15]
            repPeakVelocities = [0.32]
            repDurations = [2.5]
            thresholdPercent = 20
            isManualEntry = false
        }
    }
}

final class PersistenceTests: XCTestCase {
    func testSupportDraftUsesOnlyBuildAndWrittenFeedback() throws {
        let note = "Lock screen + timer & counts?\nWatch #2"
        let url = try XCTUnwrap(SupportDraft.url(notes: note, build: "42"))
        let email = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false))
        XCTAssertEqual(email.scheme, "mailto")
        XCTAssertEqual(email.path, "support@repvel.app")
        XCTAssertEqual(email.queryItems, [URLQueryItem(name: "subject", value: "Repvel feedback (build 42)"),
                                          URLQueryItem(name: "body", value: note)])
    }

    @MainActor
    func testUpgradeAndCorrectionSurviveReopen() async throws {
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let location = folder.appending(path: "upgrade.store")
        let id = UUID()
        let sampleID = UUID()
        try autoreleasepool {
            let old = try ModelContainer(for: Legacy.BenchSet.self, BodyWeightEntry.self,
                                         configurations: ModelConfiguration(url: location))
            old.mainContext.insert(Legacy.BenchSet(id: id))
            old.mainContext.insert(BodyWeightEntry(date: .now, weightLb: 184.1, healthSampleID: sampleID))
            try old.mainContext.save()
        }
        try autoreleasepool {
            let updated = try ModelContainer(for: BenchSet.self, BodyWeightEntry.self,
                                             configurations: ModelConfiguration(url: location))
            let context = updated.mainContext
            let set = try XCTUnwrap(context.fetch(FetchDescriptor<BenchSet>()).first)
            XCTAssertEqual(set.uuid, id)
            XCTAssertEqual(set.record.correction.outcomes, [.spotted])
            XCTAssertTrue(set.record.targetEvent.isEstimate)
            XCTAssertNil(set.record.measurement)
            let legacy = set.record
            set.update(from: legacy.correcting(RepCorrection(outcomes: [.failed])))
            try context.commitChanges()
            let added = try context.upsert([legacy])
            XCTAssertTrue(added.isEmpty)
        }
        let reopened = try ModelContainer(for: BenchSet.self, BodyWeightEntry.self,
                                         configurations: ModelConfiguration(url: location))
        let records = try reopened.mainContext.fetch(FetchDescriptor<BenchSet>())
        XCTAssertEqual(records.count, 1)
        let record = try XCTUnwrap(records.first?.record)
        XCTAssertEqual(record.id, id)
        XCTAssertEqual(record.failedAttempts, 1)
        XCTAssertEqual(record.spottedReps, 0)
        XCTAssertEqual(record.reps, 0)
        XCTAssertEqual(record.repMCVs, [0.15])
        XCTAssertEqual(record.repPeakVelocities, [0.32])
        XCTAssertEqual(record.repDurations, [2.5])
        XCTAssertNil(Analytics.days(records).first?.topSet)
        XCTAssertEqual(try reopened.mainContext.fetch(FetchDescriptor<BodyWeightEntry>()).first?.healthSampleID, sampleID)
    }

    @MainActor
    func testOfflineEditAndDuplicateDelivery() async throws {
        let memory = try ModelContainer(for: BenchSet.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let context = memory.mainContext
        let snapshot = SetRecord(date: .now, weightLb: 95, reps: 7, repMCVs: [0.3, 0.3, 0.28, 0.27, 0.26, 0.18, 0.17],
                                 bestMCV: 0.3, thresholdPercent: 20, exercise: .overheadPress)
        let corrected = snapshot.correcting(RepCorrection(outcomes: Array(repeating: .completed, count: 7), unmeasured: 1))
        let sent = try XCTUnwrap(SyncProtocol.encode(corrected))
        let received = try XCTUnwrap(SyncProtocol.decode(SetRecord.self, from: sent))
        XCTAssertEqual(try context.upsert([received]).count, 1)
        XCTAssertEqual(try context.upsert([snapshot, received]).count, 0)
        let local = try XCTUnwrap(context.fetch(FetchDescriptor<BenchSet>()).first)
        let m = SetVelocityMetrics(set: local, fallbackThreshold: 20)
        XCTAssertEqual(local.reps, 8)
        XCTAssertEqual(local.cleanMCVs.count, 7)
        XCTAssertNil(m.rackLine)
        XCTAssertNil(m.velocityLoss)
        XCTAssertEqual(m.volume, 760)
        XCTAssertNil(m.first)
        XCTAssertFalse(m.crossedThreshold)
        XCTAssertNil(local.record.targetDescription)
    }

    @MainActor
    func testFailedWriteRollsBackAndRetryPreservesID() async throws {
        enum Failure: Error { case simulatedWrite }
        let memory = try ModelContainer(for: BenchSet.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let context = memory.mainContext
        let record = SetRecord(date: .now, weightLb: 135, reps: 1, repMCVs: [0.5])
        context.insert(BenchSet(record: record))
        XCTAssertThrowsError(try context.commitChanges(using: { throw Failure.simulatedWrite }))
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<BenchSet>()), 0)
        XCTAssertEqual(try context.upsert([record]).first?.uuid, record.id)
        XCTAssertTrue(try context.upsert([record]).isEmpty)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<BenchSet>()), 1)
    }

    @MainActor
    func testSampleStorageIsSeparateAndRendererSupportsCorrections() async throws {
        let personal = try ModelContainer(for: BenchSet.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let set = BenchSet(date: .now, weightLb: 182.5, reps: 3)
        personal.mainContext.insert(set)
        try personal.mainContext.save()
        let sample = try DemoData.makeContainer()
        XCTAssertTrue(sample.configurations.allSatisfy(\.isStoredInMemoryOnly))
        XCTAssertGreaterThan(try sample.mainContext.fetchCount(FetchDescriptor<BenchSet>()), 10)
        XCTAssertEqual(try personal.mainContext.fetchCount(FetchDescriptor<BenchSet>()), 1)
        let bench = SetRecord(date: .now, weightLb: 225, reps: 5, repMCVs: DemoData.sampleSpeeds, thresholdPercent: 20)
        let empty = bench.correcting(RepCorrection(outcomes: Array(repeating: .failed, count: 5)))
        let missed = bench.correcting(RepCorrection(outcomes: Array(repeating: .completed, count: 5), unmeasured: 1))
        let long = SetRecord(date: .now, weightLb: 227.5, reps: 40, repMCVs: Array(repeating: 0.42, count: 40))
        for record in [bench, empty, missed, long, set.record] {
            let card = StoryCard(record: record, records: [], sample: true)
            let ui = try XCTUnwrap(card.render())
            XCTAssertEqual(ui.cgImage?.width, 1080)
            XCTAssertEqual(ui.cgImage?.height, 1920)
            XCTAssertNotNil(ui.pngData())
        }
    }

    @MainActor
    func testStoryKeepsTenRepsAndThreeRecordsInsideStoryMargins() throws {
        let set = SetRecord(date: .now, weightLb: 225, reps: 10,
                            repMCVs: [0.63, 0.65, 0.60, 0.56, 0.58, 0.52, 0.39, 0.41, 0.35, 0.16],
                            bestMCV: 0.65, velocityLossPercent: 75)
        let card = StoryCard(record: set, records: [.mostReps(10), .firstRepSpeed(0.63), .estimatedMax(300)], sample: true)
        let image = try XCTUnwrap(card.render())
        let source = try XCTUnwrap(image.cgImage)
        XCTAssertEqual(source.width, 1080)
        XCTAssertEqual(source.height, 1920)
        let bitmap = try XCTUnwrap(CGContext(data: nil, width: 360, height: 640, bitsPerComponent: 8,
                                             bytesPerRow: 360 * 4, space: CGColorSpaceCreateDeviceRGB(),
                                             bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        bitmap.draw(source, in: CGRect(origin: .zero, size: StoryLayout.canvas))
        let bytes = try XCTUnwrap(bitmap.data).assumingMemoryBound(to: UInt8.self)
        var outside = 0, inside = 0
        for y in 0..<640 {
            for x in 0..<360 {
                let i = (360 * y + x) * 4
                if max(bytes[i], bytes[i + 1], bytes[i + 2]) < 180 { continue }
                if x < 39 || x >= 321 || y < 90 || y >= 550 { outside += 1 }
                else { inside += 1 }
            }
        }
        XCTAssertEqual(outside, 0, "Bright report content must stay clear of Story controls")
        XCTAssertGreaterThan(inside, 3000, "The report must contain visible artwork")
        let attachment = XCTAttachment(data: try XCTUnwrap(image.pngData()), uniformTypeIdentifier: "public.png")
        attachment.name = "Repvel Story"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testTiltIsSymmetricAndBounded() {
        XCTAssertEqual(StoryLayout.tilt(.zero, width: 300), .zero)
        let left = StoryLayout.tilt(CGSize(width: -50, height: 15), width: 300)
        let right = StoryLayout.tilt(CGSize(width: 50, height: -15), width: 300)
        XCTAssertGreaterThan(right.width, 0)
        XCTAssertEqual(left.width, -right.width)
        XCTAssertEqual(left.height, -right.height)
        XCTAssertEqual(StoryLayout.tilt(CGSize(width: 800, height: -800), width: 300), CGSize(width: 1, height: -1))
    }

    @MainActor
    func testPendingReviewAndRetrySurviveRelaunch() throws {
        let name = "RepvelTests.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let empty = SetRecord(date: Date(timeIntervalSince1970: 1_800_000_001), weightLb: 240, reps: 0)
        PendingSet.remember(empty, in: defaults)
        let reopened = try XCTUnwrap(UserDefaults(suiteName: name))
        XCTAssertEqual(PendingSet.restore(from: reopened), .review(empty))
        let failed = empty.correcting(RepCorrection(outcomes: [], unmeasuredFailed: 1), at: empty.date)
        PendingSet.remember(failed, in: reopened)
        XCTAssertEqual(PendingSet.restore(from: defaults), .retry(failed))
        PendingSet.clear(in: defaults)
        XCTAssertNil(PendingSet.restore(from: reopened))
    }

    @MainActor
    func testReconnectionSendsOnlyLatestNondeletedQueuedEdits() async throws {
        let memory = try ModelContainer(for: BenchSet.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let context = memory.mainContext
        let original = SetRecord(date: .now, weightLb: 95, reps: 7, repMCVs: Array(repeating: 0.35, count: 7),
                                 exercise: .overheadPress)
        let removed = SetRecord(date: .now, weightLb: 240, reps: 1, repMCVs: [0.17])
        let other = SetRecord(date: .now, weightLb: 135, reps: 1, repMCVs: [0.58])
        try context.upsert([original, removed, other])
        let ids = Set([original.id, removed.id, UUID()])
        let edited = original.correcting(RepCorrection(outcomes: Array(repeating: .completed, count: 7), unmeasured: 1))
        try context.upsert([edited])
        var tombstones = Tombstones()
        tombstones.record([removed.id])
        let outgoing = try TransferQueue.pendingRecords(ids, in: context, excluding: tombstones)
        XCTAssertEqual(outgoing.map(\.id), [original.id])
        XCTAssertEqual(outgoing.first?.reps, 8)
        XCTAssertEqual(outgoing.first?.repMCVs.count, 7)
        let receiver = ModelContext(memory)
        try receiver.upsert(outgoing)
        try receiver.upsert([original])
        XCTAssertEqual(try receiver.fetch(FetchDescriptor<BenchSet>()).first { $0.uuid == original.id }?.reps, 8)
    }

    @MainActor
    func testSampleDoesNotRunAheadOfEarlyMorningWorkouts() {
        let now = Calendar.current.startOfDay(for: .now).addingTimeInterval(120)
        let sets = DemoData.makeRecords(now: now)
        XCTAssertTrue(sets.allSatisfy { $0.date <= now })
        XCTAssertEqual(sets.max { $0.date < $1.date }?.weightLb, 235)
        XCTAssertTrue(DemoData.makeBodyWeights(now: now).allSatisfy { $0.date <= now })
    }

    @MainActor
    func testTraceRetentionDoesNotRenewWhenNotesChange() async throws {
        let now = Date.now.addingTimeInterval(-30)
        var traces = (0...TraceStore.limit).map { i in
            MotionTrace(set: SetRecord(date: now, weightLb: 100, reps: 1), keptAt: now.addingTimeInterval(Double(i - TraceStore.limit) * 120),
                        segments: ["t,a\n1,2\n"], notes: "")
        }
        defer { for trace in traces { TraceStore.remove(trace.id) } }
        for trace in traces.dropLast() { try TraceStore.save(trace, now: now) }
        traces[0].notes = "Changed after recording"
        try TraceStore.save(traces[0], now: now)
        try TraceStore.save(try XCTUnwrap(traces.last), now: now)
        XCTAssertNil(TraceStore.load(traces[0].id, now: now))
        XCTAssertEqual(TraceStore.prune(now: now), traces.dropFirst().reversed().map(\.id))
        XCTAssertTrue(TraceStore.prune(now: now.addingTimeInterval(MotionTrace.lifetime + 1)).isEmpty)
    }

    @MainActor
    func testTraceNotesDeletionAndExpiry() async throws {
        let original = SetRecord(date: .now, weightLb: 225, reps: 1, repMCVs: [0.4])
        let trace = MotionTrace(set: original, keptAt: .now, segments: ["t,a\n1,2\n"], notes: "Rep 1")
        try TraceStore.save(trace)
        defer { TraceStore.remove(trace.id) }
        XCTAssertEqual(TraceStore.load(trace.id)?.notes, "Rep 1")
        TraceStore.remove(trace.id)
        XCTAssertNil(TraceStore.load(trace.id))
        try TraceStore.save(trace)
        XCTAssertNil(TraceStore.load(trace.id, now: trace.expiresAt.addingTimeInterval(1)))
        XCTAssertFalse(FileManager.default.fileExists(atPath: TraceStore.url(trace.id).path))
    }
}
