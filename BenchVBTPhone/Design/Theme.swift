import SwiftUI

// Shared design system for the phone app. Every screen builds from these pieces so the
// app reads as one product: grouped-background canvas, rounded "cards", big rounded
// numerals, one accent colour, and velocity-zone colours for data.

enum Theme {
    /// Brand accent — an electric mint that reads as "speed".
    static let accent = Color(red: 0.18, green: 0.86, blue: 0.62)
    static let accentSecondary = Color(red: 0.10, green: 0.62, blue: 0.95)
    static let accentGradient = LinearGradient(colors: [accent, accentSecondary],
                                               startPoint: .topLeading, endPoint: .bottomTrailing)
    /// Velocity-loss target colour.
    static let danger = Color(red: 1.00, green: 0.36, blue: 0.36)
    static let warning = Color(red: 1.00, green: 0.72, blue: 0.20)
    /// "Faster / improving".
    static let positive = Color(red: 0.16, green: 0.78, blue: 0.45)

    static let canvas = Color(.systemGroupedBackground)
    static let card = Color(.secondarySystemGroupedBackground)
    static let cardInset = Color(.tertiarySystemGroupedBackground)

    static let cornerRadius: CGFloat = 22
    static let innerCornerRadius: CGFloat = 14
    static let cardPadding: CGFloat = 16
    static let screenPadding: CGFloat = 16
    static let sectionSpacing: CGFloat = 20
}

// MARK: - Typography

// Fonts are tied to text styles so they follow Dynamic Type. At the default text size each one
// matches the fixed size it used to have (title = 28, footnote = 13, caption2 = 11).
extension Font {
    /// Hero numerals at a fixed 56 pt. Doesn't scale with Dynamic Type: prefer `.heroNumberFont()`.
    static let heroNumber = Font.system(size: 56, weight: .bold, design: .rounded)
    /// Stat-tile numerals.
    static let statNumber = Font.system(.title, design: .rounded, weight: .bold)
    static let statUnit = Font.system(.footnote, design: .rounded, weight: .semibold)
    /// Small all-caps label above a value.
    static let eyebrow = Font.system(.caption2, weight: .semibold).width(.expanded)
}

/// A system font of a custom point size that still scales with Dynamic Type, tracking `textStyle`.
/// For sizes no text style has (hero numerals, chart labels).
private struct ScaledSystemFont: ViewModifier {
    @ScaledMetric private var size: CGFloat
    private let weight: Font.Weight
    private let design: Font.Design

    init(size: CGFloat, weight: Font.Weight, design: Font.Design, relativeTo textStyle: Font.TextStyle) {
        _size = ScaledMetric(wrappedValue: size, relativeTo: textStyle)
        self.weight = weight
        self.design = design
    }

    func body(content: Content) -> some View {
        content.font(.system(size: size, weight: weight, design: design))
    }
}

extension View {
    func scaledSystemFont(size: CGFloat, weight: Font.Weight = .regular, design: Font.Design = .default,
                          relativeTo textStyle: Font.TextStyle = .body) -> some View {
        modifier(ScaledSystemFont(size: size, weight: weight, design: design, relativeTo: textStyle))
    }

    /// Hero numerals (e.g. today's best MCV): 56 pt at the default text size, scaling like Large Title.
    func heroNumberFont() -> some View {
        scaledSystemFont(size: 56, weight: .bold, design: .rounded, relativeTo: .largeTitle)
    }
}

// MARK: - Velocity zones

/// Classic bench-press velocity zones (mean concentric velocity).
enum VelocityZone: String, CaseIterable, Identifiable {
    case maxStrength, strength, strengthSpeed, speedStrength, speed

    var id: String { rawValue }

    init(mcv: Double) {
        switch mcv {
        case ..<0.35: self = .maxStrength
        case ..<0.50: self = .strength
        case ..<0.75: self = .strengthSpeed
        case ..<1.00: self = .speedStrength
        default: self = .speed
        }
    }

    var name: String {
        switch self {
        case .maxStrength: "Max strength"
        case .strength: "Strength"
        case .strengthSpeed: "Strength-speed"
        case .speedStrength: "Speed-strength"
        case .speed: "Speed"
        }
    }

    var range: String {
        switch self {
        case .maxStrength: "< 0.35"
        case .strength: "0.35–0.50"
        case .strengthSpeed: "0.50–0.75"
        case .speedStrength: "0.75–1.00"
        case .speed: "> 1.00"
        }
    }

    var color: Color {
        switch self {
        case .maxStrength: Color(red: 0.98, green: 0.36, blue: 0.42)
        case .strength: Color(red: 1.00, green: 0.62, blue: 0.24)
        case .strengthSpeed: Color(red: 0.98, green: 0.84, blue: 0.27)
        case .speedStrength: Color(red: 0.18, green: 0.86, blue: 0.62)
        case .speed: Color(red: 0.25, green: 0.66, blue: 1.00)
        }
    }
}

/// Colour for a velocity-loss %, relative to the user's threshold.
func velocityLossColor(_ percent: Double, threshold: Double) -> Color {
    if percent >= threshold { return Theme.danger }
    if percent >= threshold * 0.6 { return Theme.warning }
    return Theme.accent
}

// MARK: - Formatting

enum Fmt {
    /// "0.52" (velocity, m/s). Em dash when nil.
    static func mcv(_ v: Double?) -> String { v.map { String(format: "%.2f", $0) } ?? "—" }
    /// "225" or "227.5".
    static func weight(_ w: Double) -> String {
        w.rounded() == w ? String(Int(w)) : String(format: "%.1f", w)
    }
    /// "24%"
    static func percent(_ p: Double?) -> String { p.map { String(format: "%.0f%%", $0) } ?? "—" }
    /// "+0.03" / "−0.05"
    static func delta(_ d: Double) -> String {
        let s = String(format: "%.2f", abs(d))
        return d >= 0 ? "+\(s)" : "−\(s)"
    }
    /// "12,450"
    static func volume(_ v: Double) -> String { Int(v.rounded()).formatted(.number) }
    /// "Mon, Nov 23"
    static func day(_ d: Date) -> String { d.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()) }
    /// "Nov 23"
    static func shortDay(_ d: Date) -> String { d.formatted(.dateTime.month(.abbreviated).day()) }
    /// "Today" / "Yesterday" / "Mon, Nov 23"
    static func relativeDay(_ d: Date) -> String {
        let cal = Calendar.current
        if cal.isDateInToday(d) { return "Today" }
        if cal.isDateInYesterday(d) { return "Yesterday" }
        return day(d)
    }
}

// MARK: - Components

/// Rounded container used for every content block.
struct Card<Content: View>: View {
    var padding: CGFloat = Theme.cardPadding
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous))
    }
}

/// Small uppercase label + big value + unit, optional caption.
struct StatTile: View {
    let title: String
    let value: String
    var unit: String? = nil
    var caption: String? = nil
    var tint: Color = .primary
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        // At accessibility sizes callers stack tiles vertically; keep the label on one line
        // (shrinking rather than breaking mid-word) and let the caption wrap instead of truncating.
        let large = dynamicTypeSize.isAccessibilitySize
        VStack(alignment: .leading, spacing: 4) {
            Text(title.uppercased())
                .font(.eyebrow)
                .foregroundStyle(.secondary)
                .lineLimit(large ? 1 : nil)
                .minimumScaleFactor(large ? 0.6 : 1)
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(value)
                    .font(.statNumber)
                    .foregroundStyle(tint)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .contentTransition(.numericText())
                if let unit {
                    Text(unit).font(.statUnit).foregroundStyle(.secondary)
                }
            }
            if let caption {
                Text(caption).font(.caption).foregroundStyle(.secondary).lineLimit(large ? nil : 1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Section title with an optional trailing action.
struct SectionHeader: View {
    let title: String
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).font(.title3.weight(.bold))
            Spacer()
            if let actionTitle, let action {
                Button(actionTitle, action: action)
                    .font(.subheadline.weight(.semibold))
                    .tint(Theme.accent)
            }
        }
        .padding(.horizontal, 4)
    }
}

/// Capsule tag, e.g. a velocity zone or "Manual".
struct Pill: View {
    let text: String
    var color: Color = Theme.accent
    var systemImage: String? = nil

    var body: some View {
        HStack(spacing: 4) {
            if let systemImage { Image(systemName: systemImage) }
            Text(text)
        }
        .font(.caption.weight(.semibold))
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        // Blend toward the label colour so yellow/orange text stays legible in light mode.
        .foregroundStyle(color.mix(with: Color(.label), by: 0.3))
        .background(color.opacity(0.15), in: Capsule())
    }
}

/// Friendly empty state used inside cards/screens.
struct EmptyStateView: View {
    let title: String
    let message: String
    var systemImage: String = "applewatch.radiowaves.left.and.right"

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: systemImage)
                .scaledSystemFont(size: 40, weight: .semibold, relativeTo: .largeTitle)
                .foregroundStyle(Theme.accentGradient)
            Text(title).font(.headline)
            Text(message)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 32)
        .padding(.horizontal, 24)
    }
}

extension View {
    /// Standard scroll-screen canvas.
    func screenBackground() -> some View {
        background(Theme.canvas.ignoresSafeArea())
    }
}
