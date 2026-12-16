import Charts
import SwiftData
import SwiftUI
import VBTCore

/// Body-weight log: current weight, trend chart, strength relative to body weight.
struct BodyWeightView: View {
    @Query(sort: \BodyWeightEntry.date, order: .reverse) private var entries: [BodyWeightEntry]
    @Query(sort: \BenchSet.date) private var sets: [BenchSet]
    @Environment(\.modelContext) private var context
    @AppStorage(PhoneSettingsKeys.mvt) private var mvt: Double = OneRepMax.benchMVT

    @State private var showingLog = ProcessInfo.processInfo.arguments.contains("-logWeight")
    @State private var range: BodyRange = .threeMonths
    @State private var importMessage: String?
    @State private var importing = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.sectionSpacing) {
                    if let latest = entries.first {
                        BodyHeroCard(entries: entries, latest: latest)
                        BodyChartCard(entries: entries, range: $range)
                        if let ratio = strengthRatio(bodyweight: latest.weightLb) {
                            BodyStrengthCard(ratio: ratio)
                        }
                        recentList
                    } else {
                        Card {
                            EmptyStateView(title: "Log your body weight",
                                           message: "Track your weight here and see your bench relative to body weight. Readings can also go to Apple Health.",
                                           systemImage: "scalemass")
                        }
                        .padding(.top, 8)
                    }
                }
                .padding(.horizontal, Theme.screenPadding)
                .padding(.bottom, 24)
            }
            .screenBackground()
            .navigationTitle("Body")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button {
                            Task { await importFromHealth() }
                        } label: {
                            Label("Import from Apple Health", systemImage: "heart.text.square")
                        }
                    } label: {
                        Image(systemName: importing ? "arrow.triangle.2.circlepath" : "ellipsis")
                    }
                    .disabled(importing)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showingLog = true } label: { Image(systemName: "plus") }
                        .accessibilityLabel("Log body weight")
                }
            }
            .sheet(isPresented: $showingLog) {
                BodyWeightLogSheet(lastWeight: entries.first?.weightLb ?? 185)
                    .presentationDetents([.medium])
            }
            .alert("Apple Health", isPresented: Binding(get: { importMessage != nil }, set: { if !$0 { importMessage = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(importMessage ?? "")
            }
        }
    }

    // MARK: Recent readings

    private var recentList: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(title: "Readings")
            Card(padding: 0) {
                VStack(spacing: 0) {
                    ForEach(Array(entries.prefix(30).enumerated()), id: \.element.persistentModelID) { i, e in
                        if i > 0 { Divider().padding(.leading, Theme.cardPadding) }
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(Fmt.relativeDay(e.date)).font(.subheadline.weight(.semibold))
                                Text(e.date.formatted(date: .omitted, time: .shortened))
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            if e.healthSampleID != nil {
                                Image(systemName: "heart.fill").font(.caption2).foregroundStyle(.pink)
                                    .accessibilityLabel("In Apple Health")
                            }
                            Text(BodyFmt.lb(e.weightLb))
                                .font(.body.weight(.semibold).monospacedDigit())
                            Text("lb").font(.caption).foregroundStyle(.secondary)
                        }
                        .padding(.horizontal, Theme.cardPadding)
                        .padding(.vertical, 11)
                        .contentShape(Rectangle())
                        .contextMenu {
                            Button("Delete", systemImage: "trash", role: .destructive) { delete(e) }
                        }
                    }
                }
            }
            if entries.count > 30 {
                Text("Showing the latest 30 of \(entries.count) readings")
                    .font(.caption).foregroundStyle(.secondary).padding(.horizontal, 4)
            }
            Text("Long-press a reading to delete it.")
                .font(.caption).foregroundStyle(.tertiary).padding(.horizontal, 4)
        }
    }

    private func delete(_ e: BodyWeightEntry) {
        let id = e.healthSampleID
        context.delete(e)
        do {
            try context.commitChanges()
            if let id { Task { await HealthService.shared.deleteBodyWeight(sampleID: id) } }
        } catch { importMessage = "Couldn’t delete this reading. Try again." }
    }

    // MARK: Strength ratio

    private func strengthRatio(bodyweight: Double) -> BodyStrengthCard.Ratio? {
        guard bodyweight > 0 else { return nil }
        let bench = sets.filter { $0.exercise == .benchPress }.map(\.record)
        guard let last = bench.map(\.date).max() else { return nil }
        // Current estimate, or the one from your last two weeks of bench if you haven't benched lately.
        let est = Analytics.estimator(.benchPress, benchMVT: mvt)
        if let e = est.estimate(history: bench, asOf: .now) ?? est.estimate(history: bench, asOf: last), e.value > 0 {
            return .init(oneRepMax: e.value, bodyweight: bodyweight,
                         source: e.isLowerBound ? "bench estimate (a floor)" : "bench estimate")
        }
        return nil
    }

    // MARK: Health import

    private func importFromHealth() async {
        importing = true
        defer { importing = false }
        do {
            let samples = try await HealthService.shared.fetchBodyWeights()
            let known = Set(entries.compactMap(\.healthSampleID))
            var added = 0
            for s in samples where !known.contains(s.id) {
                // Skip readings this app already has (same time, same weight).
                let dup = entries.contains { abs($0.date.timeIntervalSince(s.date)) < 120 && abs($0.weightLb - s.lb) < 0.05 }
                if dup { continue }
                context.insert(BodyWeightEntry(date: s.date, weightLb: (s.lb * 10).rounded() / 10, healthSampleID: s.id))
                added += 1
            }
            try context.commitChanges()
            importMessage = added == 0 ? "No new readings found in Apple Health." : "Imported \(added) reading\(added == 1 ? "" : "s")."
        } catch {
            importMessage = "Couldn’t import readings. \(error.localizedDescription)"
        }
    }
}

// MARK: - Pieces

enum BodyFmt {
    static func lb(_ v: Double) -> String { String(format: "%.1f", v) }
    static func signedLb(_ v: Double) -> String {
        let s = String(format: "%.1f", abs(v))
        return v > 0.04 ? "+\(s)" : v < -0.04 ? "−\(s)" : "±0.0"
    }
}

enum BodyRange: String, CaseIterable, Identifiable {
    case month = "1M", threeMonths = "3M", year = "1Y"
    var id: String { rawValue }
    var days: Int { switch self { case .month: 30; case .threeMonths: 90; case .year: 365 } }
}

private struct BodyHeroCard: View {
    let entries: [BodyWeightEntry]   // newest first
    let latest: BodyWeightEntry

    var body: some View {
        ReportCard {
            VStack(alignment: .leading, spacing: 14) {
                AdaptiveStack(verticalSpacing: 4) {
                    Label("BODY WEIGHT", systemImage: "scalemass.fill")
                        .font(.eyebrow)
                        .foregroundStyle(Theme.accent)
                    Spacer(minLength: 0)
                    Text(Fmt.relativeDay(latest.date)).font(.subheadline).foregroundStyle(Theme.mist)
                }
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(BodyFmt.lb(latest.weightLb))
                        .heroNumberFont()
                        .foregroundStyle(Theme.accent)
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                        .contentTransition(.numericText())
                    Text("lb").font(.title2.weight(.semibold)).foregroundStyle(Theme.mist)
                }
                Divider()
                AdaptiveStack(alignment: .top, verticalSpacing: 12) {
                    StatTile(title: "7-day avg", value: BodyWeightMath.average(entries).map(BodyFmt.lb) ?? "—", unit: "lb")
                    StatTile(title: "vs 7 days", value: change(7), unit: "lb", tint: .primary)
                    StatTile(title: "vs 30 days", value: change(30), unit: "lb", tint: .primary)
                }
            }
        }
    }

    private func change(_ days: Int) -> String {
        guard let old = BodyWeightMath.reading(entries, daysBeforeLatest: days) else { return "—" }
        return BodyFmt.signedLb(latest.weightLb - old.weightLb)
    }
}

private struct BodyChartCard: View {
    let entries: [BodyWeightEntry]
    @Binding var range: BodyRange
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    private var large: Bool { dynamicTypeSize.isAccessibilitySize }

    private var visible: [BodyWeightEntry] {
        let cutoff = Calendar.current.date(byAdding: .day, value: -range.days, to: .now) ?? .distantPast
        return entries.filter { $0.date >= cutoff }.sorted { $0.date < $1.date }
    }

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 14) {
                AdaptiveStack(verticalSpacing: 10) {
                    Text("Trend").font(.headline)
                    Spacer(minLength: 0)
                    Picker("Range", selection: $range) {
                        ForEach(BodyRange.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .frame(width: large ? nil : 150)
                }
                if visible.count >= 2 {
                    chart
                    AdaptiveStack(spacing: 14, verticalSpacing: 6) {
                        legend(color: Theme.accent, text: "7-day average", line: true)
                        legend(color: .secondary, text: "Daily reading", line: false)
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                } else {
                    Text("Log a few more readings to see your trend.")
                        .font(.subheadline).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, minHeight: 120)
                }
            }
        }
    }

    private var chart: some View {
        let avg = BodyWeightMath.movingAverage(visible)
        let values = visible.map(\.weightLb)
        let lo = (values.min() ?? 0) - 1, hi = (values.max() ?? 0) + 1
        return Chart {
            ForEach(visible, id: \.persistentModelID) { e in
                PointMark(x: .value("Date", e.date), y: .value("Weight", e.weightLb))
                    .symbolSize(18)
                    .foregroundStyle(Color.secondary.opacity(0.45))
            }
            ForEach(avg, id: \.date) { p in
                LineMark(x: .value("Date", p.date), y: .value("7-day avg", p.lb))
                    .interpolationMethod(.catmullRom)
                    .lineStyle(StrokeStyle(lineWidth: 3, lineCap: .round))
                    .foregroundStyle(Theme.accent)
            }
        }
        .chartYScale(domain: lo...hi)
        .chartYAxis {
            AxisMarks(position: .leading, values: .automatic(desiredCount: large ? 3 : 4)) { _ in
                AxisGridLine().foregroundStyle(Color.secondary.opacity(0.15))
                AxisValueLabel()
            }
        }
        .chartXAxis {
            // Huge date labels collide at accessibility sizes; two endpoints-ish labels are enough.
            AxisMarks(values: .automatic(desiredCount: large ? 2 : 4)) { _ in
                AxisValueLabel(format: .dateTime.month(.abbreviated).day(), collisionResolution: .greedy)
            }
        }
        .frame(height: large ? 280 : 200)
    }

    private func legend(color: Color, text: String, line: Bool) -> some View {
        HStack(spacing: 6) {
            if line {
                Capsule().fill(Theme.accentGradient).frame(width: 16, height: 3)
            } else {
                Circle().fill(color.opacity(0.45)).frame(width: 6, height: 6)
            }
            Text(text)
        }
    }
}

struct BodyStrengthCard: View {
    struct Ratio {
        var oneRepMax: Double
        var bodyweight: Double
        var source: String
        var value: Double { oneRepMax / bodyweight }
    }
    let ratio: Ratio
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// Rough bench standards relative to body weight (adult male lifters).
    private let marks: [(label: String, x: Double)] = [("Novice", 0.75), ("Intermediate", 1.25), ("Advanced", 1.5), ("Elite", 2.0)]

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 14) {
                Label("RELATIVE STRENGTH", systemImage: "figure.strengthtraining.traditional")
                    .font(.eyebrow)
                    .foregroundStyle(Theme.accent)
                AdaptiveStack(alignment: .firstTextBaseline, spacing: 4, verticalSpacing: 0) {
                    Text(String(format: "%.2f", ratio.value))
                        .font(.statNumber.weight(.heavy))
                        .monospacedDigit()
                        .lineLimit(1)
                    Text("× body weight").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                }
                scale
                if dynamicTypeSize.isAccessibilitySize {
                    // Tick labels under the bar would overlap at this size; list the standards instead.
                    FlowLayout(spacing: 12, lineSpacing: 4) {
                        ForEach(marks, id: \.label) { m in
                            Text("\(m.label) \(String(format: "%g", m.x))×")
                                .font(.caption2.weight(.medium))
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                    }
                }
                Text("Est. 1RM \(Fmt.weight(ratio.oneRepMax.rounded())) lb from your \(ratio.source) ÷ \(BodyFmt.lb(ratio.bodyweight)) lb body weight.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var scale: some View {
        let lo = 0.5, hi = 2.25
        return GeometryReader { geo in
            let w = geo.size.width
            let x = { (v: Double) in CGFloat((min(max(v, lo), hi) - lo) / (hi - lo)) * w }
            ZStack(alignment: .topLeading) {
                Capsule()
                    .fill(LinearGradient(colors: [VelocityZone.strength.color.opacity(0.35), Theme.accent.opacity(0.5), Theme.accentSecondary.opacity(0.6)],
                                         startPoint: .leading, endPoint: .trailing))
                    .frame(height: 8)
                ForEach(marks, id: \.label) { m in
                    VStack(spacing: 4) {
                        Rectangle().fill(Color.secondary.opacity(0.5)).frame(width: 1.5, height: 12)
                        if !dynamicTypeSize.isAccessibilitySize {
                            Text(m.label).scaledSystemFont(size: 9, weight: .medium, relativeTo: .caption2).foregroundStyle(.secondary).fixedSize()
                        }
                    }
                    .position(x: x(m.x), y: 18)
                }
                Circle()
                    .fill(.white)
                    .overlay(Circle().stroke(Theme.accent, lineWidth: 3))
                    .frame(width: 18, height: 18)
                    .shadow(color: .black.opacity(0.15), radius: 3, y: 1)
                    .position(x: x(ratio.value), y: 4)
            }
        }
        .frame(height: dynamicTypeSize.isAccessibilitySize ? 24 : 36)
        .padding(.horizontal, 6)
    }
}
