import SwiftData
import SwiftUI
import VBTCore

/// Trends tab: strength estimate, load–velocity profile, a per-weight tracker and weekly volume.
struct TrendsView: View {
    @Query(sort: \BenchSet.date) private var allSets: [BenchSet]
    /// Latest body weight sets how fast the projection may climb (stronger for your size = slower).
    @Query(sort: \BodyWeightEntry.date, order: .reverse) private var bodyWeights: [BodyWeightEntry]
    @AppStorage(PhoneSettingsKeys.mvt) private var benchMVT: Double = OneRepMax.benchMVT
    @AppStorage("trends.exercise") private var exerciseRaw = Exercise.benchPress.rawValue

    private var exercise: Exercise {
        let selected = Exercise(stored: exerciseRaw)
        return loggedExercises.contains(selected) ? selected : (loggedExercises.first ?? .benchPress)
    }
    /// Lifts with at least one set, bench always first.
    private var loggedExercises: [Exercise] {
        let have = Set(allSets.filter { $0.reps > 0 }.map(\.exerciseRaw))
        return Exercise.allCases.filter { have.contains($0.rawValue) }
    }
    /// Trends are per lift: a squat and a bench don't share a load–velocity profile.
    private var sets: [BenchSet] { allSets.filter { $0.exerciseRaw == exercise.rawValue && $0.reps > 0 } }
    /// The bench MVT is user-tunable in Settings; other lifts use literature defaults.
    private var estimator: StrengthEstimator { Analytics.estimator(exercise, benchMVT: benchMVT) }
    @AppStorage("trends.range") private var range: TrendsRange = .twelveWeeks

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                ScrollView {
                    if loggedExercises.count > 1 {
                        Menu {
                            Picker("Lift", selection: Binding(get: { exercise.rawValue }, set: { exerciseRaw = $0 })) {
                                ForEach(loggedExercises) { Text($0.name).tag($0.rawValue) }
                            }
                        } label: {
                            HStack {
                                Text(exercise.name).font(.headline)
                                Spacer()
                                Image(systemName: "chevron.up.chevron.down")
                            }.padding().background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.innerCornerRadius))
                        }
                        .accessibilityLabel("Choose lift, \(exercise.name)")
                        .padding(.horizontal, Theme.screenPadding)
                        .padding(.top, 8)
                    }
                    if sets.isEmpty {
                        Card {
                            EmptyStateView(
                                title: "No trends yet",
                                message: "Save a few \(exercise.shortName.lowercased()) sets from Repvel on your Apple Watch. Your strength estimate, bar-speed trends and weekly volume will appear here.",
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
                TrendsStrengthHeroCard(model: strength)
                if let profile = strength.breakdown.fittedProfile {
                    TrendsProfileChartCard(profile: profile, points: strength.points, mvt: estimator.mvt)
                        .id("profile")
                }
                TrendsProjectionCard(projection: strength.projection, exercise: exercise)
                    .id("projection")
            }

            VStack(spacing: 12) {
                AdaptiveStack(alignment: .center) {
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
        let records = sets.map(\.record)
        let est = estimator

        // Current estimate from the last two weeks; if you haven't done this lift lately, the
        // estimate as of your last session.
        var asOf = now
        var breakdown = est.breakdown(history: records, asOf: now)
        if breakdown.estimate == nil, let last = records.map(\.date).max() {
            asOf = last
            breakdown = est.breakdown(history: records, asOf: last)
        }
        let isCurrent = asOf == now

        // Same estimate four weeks earlier.
        var previous: E1RMEstimate?
        if isCurrent, let then = Calendar.current.date(byAdding: .day, value: -28, to: now) {
            previous = est.estimate(history: records, asOf: then)
        }

        let windowStart = asOf.addingTimeInterval(-Double(StrengthEstimator.profileDays) * 86_400)
        let points = sets
            .filter { !$0.isManualEntry && $0.date >= windowStart && $0.date <= asOf }
            .compactMap { s in s.bestMCV.map { TrendsLVPoint(id: s.uuid, weight: s.weightLb, mcv: $0) } }

        return TrendsStrengthModel(exercise: exercise,
                                   breakdown: breakdown,
                                   asOf: isCurrent ? nil : asOf,
                                   previous: previous,
                                   points: points,
                                   projection: PRProjection.project(est.dailyEstimates(records), now: now,
                                                                     context: .init(exercise: exercise,
                                                                                    bodyWeightLb: bodyWeights.first?.weightLb)))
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
    let exercise: Exercise
    let breakdown: StrengthEstimator.Breakdown
    /// nil = current (last two weeks); otherwise the date of the last session it's based on.
    let asOf: Date?
    let previous: E1RMEstimate?
    /// Velocity sets in the profile window.
    let points: [TrendsLVPoint]
    let projection: PRProjection.Result

    var estimate: E1RMEstimate? { breakdown.estimate }

    /// Change vs four weeks ago, only when both are real estimates (not floors).
    var delta: Double? {
        guard let now = estimate, let then = previous, !now.isLowerBound, !then.isLowerBound else { return nil }
        return now.value - then.value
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
@MainActor
enum TrendsDebug {
    static func scroll(_ proxy: ScrollViewProxy) {
        #if DEBUG
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "-scrollTo"), i + 1 < args.count else { return }
        let target = args[i + 1]
        Task {
            try? await Task.sleep(for: .seconds(0.4))
            proxy.scrollTo(target, anchor: .top)
        }
        #endif
    }
}
