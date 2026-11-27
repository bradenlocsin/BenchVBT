import SwiftData
import SwiftUI
import VBTCore

/// Trends tab: strength estimate, load–velocity profile, a per-weight tracker and weekly volume.
struct TrendsView: View {
    @Query(sort: \BenchSet.date) private var allSets: [BenchSet]
    @AppStorage(PhoneSettingsKeys.mvt) private var benchMVT: Double = OneRepMax.benchMVT
    @AppStorage("trends.exercise") private var exerciseRaw = Exercise.benchPress.rawValue

    private var exercise: Exercise { Exercise(stored: exerciseRaw) }
    /// Lifts with at least one set, bench always first.
    private var loggedExercises: [Exercise] {
        let have = Set(allSets.map(\.exerciseRaw))
        return Exercise.allCases.filter { $0 == .benchPress || have.contains($0.rawValue) }
    }
    /// Trends are per lift: a squat and a bench don't share a load–velocity profile.
    private var sets: [BenchSet] { allSets.filter { $0.exerciseRaw == exercise.rawValue } }
    /// The bench MVT is user-tunable in Settings; other lifts use literature defaults.
    private var mvt: Double { exercise == .benchPress ? benchMVT : exercise.defaultMVT }
    @AppStorage("trends.range") private var range: TrendsRange = .twelveWeeks

    /// Window the current load–velocity profile is fitted on.
    private static let profileDays = 42

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                ScrollView {
                    if loggedExercises.count > 1 {
                        Picker("Lift", selection: $exerciseRaw.animation(.snappy)) {
                            ForEach(loggedExercises) { Text($0.shortName).tag($0.rawValue) }
                        }
                        .pickerStyle(.segmented)
                        .padding(.horizontal, Theme.screenPadding)
                        .padding(.top, 8)
                    }
                    if sets.isEmpty {
                        Card {
                            EmptyStateView(
                                title: "No trends yet",
                                message: "Save a few \(exercise.shortName.lowercased()) sets from BenchVBT on your Apple Watch. Your strength estimate, bar-speed trends and weekly volume will appear here.",
                                systemImage: "chart.xyaxis.line")
                        }
                        .padding(.horizontal, Theme.screenPadding)
                        .padding(.top, 8)
                    } else {
                        content
                    }
                }
                .screenBackground()
                .navigationTitle("Trends")
                .onAppear { TrendsDebug.scroll(proxy) }
            }
        }
    }

    // MARK: - Content

    private var content: some View {
        let strength = strengthModel
        let cutoff = range.cutoff()
        return VStack(spacing: Theme.sectionSpacing) {
            VStack(spacing: 12) {
                TrendsStrengthHeroCard(model: strength, epleyBest: Analytics.bestEstimatedOneRepMax(sets), mvt: mvt)
                if let profile = strength.profile, strength.estimate != nil {
                    TrendsProfileChartCard(profile: profile, points: strength.points, mvt: mvt)
                        .id("profile")
                }
            }

            VStack(spacing: 12) {
                HStack(alignment: .center) {
                    SectionHeader(title: "Progress")
                    Picker("Range", selection: $range.animation(.snappy)) {
                        ForEach(TrendsRange.allCases) { Text($0.label).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 168)
                }
                .id("progress")
                TrendsLoadTrackerCard(allSets: sets, cutoff: cutoff, range: range)
                    .id("tracker")
                TrendsWeeklyCard(sets: sets, cutoff: cutoff, range: range)
                    .id("weekly")
            }
        }
        .padding(.horizontal, Theme.screenPadding)
        .padding(.top, 4)
        .padding(.bottom, 28)
    }

    // MARK: - Strength model

    private var strengthModel: TrendsStrengthModel {
        let now = Date.now
        let velocitySets = sets.filter { !$0.isManualEntry && $0.bestMCV != nil }

        var window: Int? = Self.profileDays
        var profile = Analytics.profile(sets, days: window, now: now)
        if profile?.trendsEstimate(mvt: mvt) == nil {
            // Nothing recent enough: fall back to all history.
            window = nil
            profile = Analytics.profile(sets, days: nil, now: now)
        }
        let cutoff = window.flatMap { Calendar.current.date(byAdding: .day, value: -$0, to: now) }
        let points = velocitySets
            .filter { s in cutoff.map { s.date >= $0 } ?? true }
            .compactMap { s in s.bestMCV.map { TrendsLVPoint(id: s.uuid, weight: s.weightLb, mcv: $0) } }

        // Same window, four weeks earlier.
        var previous: Double?
        if let window, let then = Calendar.current.date(byAdding: .day, value: -28, to: now) {
            let earlier = sets.filter { $0.date <= then }
            previous = Analytics.profile(earlier, days: window, now: then)?.trendsEstimate(mvt: mvt)
        }

        return TrendsStrengthModel(profile: profile,
                                   estimate: profile?.trendsEstimate(mvt: mvt),
                                   previousEstimate: previous,
                                   windowDays: window,
                                   points: points,
                                   distinctVelocityLoads: Set(velocitySets.map(\.weightLb)).count)
    }
}

// MARK: - Shared Trends helpers

enum TrendsRange: String, CaseIterable, Identifiable {
    case fourWeeks, twelveWeeks, all

    var id: String { rawValue }

    var label: String {
        switch self {
        case .fourWeeks: "4W"
        case .twelveWeeks: "12W"
        case .all: "All"
        }
    }

    var days: Int? {
        switch self {
        case .fourWeeks: 28
        case .twelveWeeks: 84
        case .all: nil
        }
    }

    /// Phrase for captions, e.g. "last 4 weeks".
    var phrase: String {
        switch self {
        case .fourWeeks: "last 4 weeks"
        case .twelveWeeks: "last 12 weeks"
        case .all: "all time"
        }
    }

    func cutoff(now: Date = .now) -> Date? {
        days.flatMap { Calendar.current.date(byAdding: .day, value: -$0, to: Calendar.current.startOfDay(for: now)) }
    }
}

struct TrendsLVPoint: Identifiable {
    let id: UUID
    let weight: Double
    let mcv: Double
}

struct TrendsStrengthModel {
    let profile: LoadVelocityProfile?
    let estimate: Double?
    let previousEstimate: Double?
    /// nil = all history.
    let windowDays: Int?
    let points: [TrendsLVPoint]
    let distinctVelocityLoads: Int
}

extension LoadVelocityProfile {
    /// e1RM at the MVT, or nil if the fit extrapolates to something implausible.
    func trendsEstimate(mvt: Double) -> Double? {
        let e = estimatedOneRepMax(mvt: mvt)
        guard e.isFinite, e > 0, e >= weightRange.upperBound * 0.9, e <= weightRange.upperBound * 2.5 else { return nil }
        return e
    }
}

/// Title + one-line explanation used at the top of each Trends card.
struct TrendsCardHeader<Trailing: View>: View {
    let title: String
    var subtitle: String? = nil
    var systemImage: String
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: systemImage)
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(Theme.accent)
                .frame(width: 28, height: 28)
                .background(Theme.accent.opacity(0.14), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                if let subtitle {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 8)
            trailing
        }
    }
}

extension TrendsCardHeader where Trailing == EmptyView {
    init(title: String, subtitle: String? = nil, systemImage: String) {
        self.init(title: title, subtitle: subtitle, systemImage: systemImage) { EmptyView() }
    }
}

enum TrendsFormat {
    /// "+8" / "−3" / "0" (whole numbers, typographic minus).
    static func signedInt(_ d: Double) -> String {
        let r = Int(d.rounded())
        if r > 0 { return "+\(r)" }
        if r < 0 { return "−\(abs(r))" }
        return "0"
    }
}

/// `-scrollTo <id>` launch argument (debug builds only) for screenshots of lower cards.
enum TrendsDebug {
    static func scroll(_ proxy: ScrollViewProxy) {
        #if DEBUG
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "-scrollTo"), i + 1 < args.count else { return }
        let target = args[i + 1]
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { proxy.scrollTo(target, anchor: .top) }
        #endif
    }
}
