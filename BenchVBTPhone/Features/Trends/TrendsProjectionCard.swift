import SwiftUI
import VBTCore

/// "At this rate" 1RM 4 and 12 weeks out, or why there's no projection yet.
struct TrendsProjectionCard: View {
    let projection: PRProjection.Result
    let exercise: Exercise

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 14) {
                TrendsCardHeader(title: "Projected 1RM",
                                 subtitle: "Projection, not a promise. Based on your estimated 1RM per session.",
                                 systemImage: "chart.line.uptrend.xyaxis")
                content
            }
        }
    }

    @ViewBuilder private var content: some View {
        switch projection {
        case let .notEnoughData(sessions, weeks):
            message("Projections start after \(PRProjection.minSessions) sessions of \(exercise.shortName.lowercased()) in at least \(PRProjection.minWeeks) different weeks, \(PRProjection.minRecentWeeks) of them in the last 4 weeks. So far: \(sessions) session\(sessions == 1 ? "" : "s") in \(weeks) week\(weeks == 1 ? "" : "s").")
        case let .tooOld(daysSinceLast):
            message("Your last \(exercise.shortName.lowercased()) session was \(daysSinceLast) days ago, too long to say where you are now. Log a session to see a projection again.")
        case let .flat(current, change, sessions):
            VStack(alignment: .leading, spacing: 6) {
                Text(change <= -1 ? "Trending down" : "Holding steady")
                    .font(.headline)
                message("Your estimate is about \(Fmt.weight(current.rounded())) lb and has \(change <= -1 ? "dropped \(Fmt.weight(abs(change).rounded())) lb" : "barely moved") over \(sessions) sessions, so there's nothing to project yet.")
            }
        case let .rising(current, targets, sessions):
            VStack(alignment: .leading, spacing: 0) {
                row(label: "Now", detail: "Trend at last session", value: Fmt.weight(current.rounded()), range: nil)
                ForEach(targets, id: \.weeksAhead) { t in
                    Divider()
                    row(label: "In \(t.weeksAhead) weeks", detail: Fmt.shortDay(t.date),
                        value: "~\(Fmt.weight(t.value.rounded()))",
                        range: "\(Fmt.weight(t.low.rounded()))–\(Fmt.weight(t.high.rounded()))")
                }
            }
            message(footnote(sessions: sessions, capped: targets.contains { $0.isCapped }))
        }
    }

    private func row(label: String, detail: String, value: String, range: String?) -> some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(label).font(.subheadline.weight(.semibold))
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    Text(value)
                        .font(.system(.title3, design: .rounded, weight: .bold))
                    Text("lb").font(.statUnit).foregroundStyle(.secondary)
                }
                if let range {
                    Text(range + " lb").font(.caption).foregroundStyle(.secondary)
                }
            }
            .monospacedDigit()
        }
        .padding(.vertical, 8)
    }

    private func message(_ text: String) -> some View {
        Text(text)
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func footnote(sessions: Int, capped: Bool) -> String {
        var text = "At this rate, from \(sessions) sessions. Gains usually slow over time, and so does this trend."
        if capped {
            text += " Held to a realistic weekly gain for how strong you already are for your size"
            text += PRProjection.isUpperBody(exercise) ? " (upper-body lifts a bit slower)." : "."
        }
        return text
    }
}
