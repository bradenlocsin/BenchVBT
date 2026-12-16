import SwiftUI

// Keep action colors, chart fills and text contrast separate. Set summaries use
// the same palette as the exported card in either appearance.
enum Theme {
    /// Bright mint is a fill. Text and icons use a darker variant on light backgrounds.
    private static func adaptive(_ light: UInt32, _ dark: UInt32) -> Color {
        Color(uiColor: UIColor { traits in
            let hex = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: CGFloat((hex >> 16) & 255) / 255, green: CGFloat((hex >> 8) & 255) / 255,
                           blue: CGFloat(hex & 255) / 255, alpha: 1)
        })
    }
    static let ink = Color(red: 0.025, green: 0.105, blue: 0.14)
    static let mint = Color(red: 0.19, green: 0.88, blue: 0.67)
    static let sky = Color(red: 0.34, green: 0.77, blue: 1)
    static let night = Color(red: 0.031, green: 0.067, blue: 0.098)
    static let mist = Color(red: 0.64, green: 0.73, blue: 0.78)
    static let amber = Color(red: 1, green: 0.78, blue: 0.35)
    static let accent = adaptive(0x007969, 0x31E1AF)
    static let accentSecondary = adaptive(0x1267A6, 0x6AC9FF)
    static let chartBlue = adaptive(0x44ACE3, 0x409AC6)
    static let chartMint = adaptive(0x17C994, 0x30E0AC)
    static let chartAmber = adaptive(0xFFAD36, 0xFFC759)
    static let accentGradient = LinearGradient(colors: [mint, sky], startPoint: .leading, endPoint: .trailing)
    static let danger = adaptive(0xAE2439, 0xFF8995)
    static let warning = adaptive(0x8C5007, 0xFFC761)
    static let positive = accent

    static let canvas = adaptive(0xF2F5F8, 0x060D13)
    static let card = adaptive(0xFFFFFF, 0x111E28)
    static let cardInset = adaptive(0xF0F5F7, 0x192B36)
    static let muted = adaptive(0x516472, 0xA4BAC7)
    static let line = adaptive(0x183941, 0xB8DDF7).opacity(0.115)

    static let cornerRadius: CGFloat = 24
    static let innerCornerRadius: CGFloat = 14
    static let cardPadding: CGFloat = 16
    static let screenPadding: CGFloat = 16
    static let sectionSpacing: CGFloat = 16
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
    static let eyebrow = Font.system(.caption2, design: .rounded, weight: .bold).width(.expanded)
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

/// A quiet two-tone wash behind a workout result. Shared with the 3× export.
struct ReportBackground: View {
    var body: some View {
        ZStack {
            Theme.night
            RadialGradient(colors: [Theme.mint.opacity(0.15), .clear], center: .topTrailing,
                           startRadius: 0, endRadius: 350)
            RadialGradient(colors: [Theme.sky.opacity(0.08), .clear], center: .bottomLeading,
                           startRadius: 0, endRadius: 320)
        }
    }
}

struct ReportCard<Content: View>: View {
    var padding: CGFloat = 20
    @ViewBuilder var content: Content
    @Environment(\.colorScheme) private var appearance

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous)
        content
            .foregroundStyle(.white)
            .environment(\.colorScheme, .dark)
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background { ReportBackground().clipShape(shape) }
            .overlay { shape.strokeBorder(.white.opacity(appearance == .dark ? 0.12 : 0.04), lineWidth: 1) }
            .shadow(color: Theme.ink.opacity(appearance == .dark ? 0 : 0.09), radius: 10, y: 5)
    }
}

/// Weight and count are the headline. Units stay close to the numbers at every size.
struct SetHeadline: View {
    let weight: Double
    let reps: Int
    var size: CGFloat = 46

    @ScaledMetric(relativeTo: .largeTitle) private var scale: CGFloat = 1

    var body: some View {
        // One attributed line scales the two values together for fractional
        // weights, longer sets and large type.
        let number = Font.system(size: size * scale, weight: .bold, design: .rounded)
        let unit = Font.system(size: 17 * scale, weight: .semibold, design: .rounded)
        let load = Text(Fmt.weight(weight)).font(number).tracking(-1.2)
        let count = Text("\(reps)").font(number).tracking(-1.2)
        let pounds = Text("lb").font(unit).foregroundStyle(Theme.mist)
        let repsUnit = Text(reps == 1 ? "rep" : "reps").font(unit).foregroundStyle(Theme.mist)
        let times = Text("×").font(.system(size: 28 * scale, weight: .medium, design: .rounded)).foregroundStyle(Theme.mist)
        Text("\(load) \(pounds)  \(times)  \(count) \(repsUnit)")
            .font(unit).lineLimit(1).minimumScaleFactor(0.45)
            .contentTransition(.numericText())
            .accessibilityLabel("\(Fmt.weight(weight)) pounds, \(reps) completed")
    }
}

/// The shared title treatment for workout summaries.
struct ReportLabel: View {
    let text: String
    var color = Theme.mist

    init(_ text: String, color: Color = Theme.mist) {
        self.text = text
        self.color = color
    }

    var body: some View {
        Text(text.uppercased()).font(.system(.caption, design: .rounded, weight: .bold))
            .tracking(1.25).foregroundStyle(color)
    }
}

struct BrandMark: View {
    var body: some View {
        Canvas { context, size in
            for i in RepvelMark.colors.indices {
                let c = RepvelMark.colors[i]
                let fill = Color(red: c[0], green: c[1], blue: c[2])
                context.fill(Path(RepvelMark.bar(i, in: CGRect(origin: .zero, size: size))), with: .color(fill))
            }
        }.accessibilityHidden(true)
    }
}

/// A standard surface for controls and supporting detail.
struct Card<Content: View>: View {
    var padding: CGFloat = Theme.cardPadding
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous)
                    .strokeBorder(Theme.line, lineWidth: 0.5)
                    .allowsHitTesting(false)
            }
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
                .foregroundStyle(Theme.muted)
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
        // The fill is much quieter than the label.
        .foregroundStyle(color.mix(with: Color(.label), by: 0.10))
        .background(color.opacity(0.1), in: Capsule())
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
                .foregroundStyle(Theme.accent)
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
