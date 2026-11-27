import SwiftUI

/// Reference legend of the five bench velocity zones.
struct SettingsZonesSection: View {
    var body: some View {
        Section {
            VStack(alignment: .leading, spacing: 14) {
                // Spectrum bar, slowest → fastest.
                HStack(spacing: 3) {
                    ForEach(VelocityZone.allCases) { z in
                        z.color.frame(height: 8)
                    }
                }
                .clipShape(Capsule())

                VStack(spacing: 12) {
                    ForEach(VelocityZone.allCases.reversed()) { z in
                        HStack(spacing: 12) {
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(z.color.gradient)
                                .frame(width: 24, height: 24)
                                .overlay {
                                    Image(systemName: Self.symbol(z))
                                        .font(.system(size: 11, weight: .bold))
                                        .foregroundStyle(.black.opacity(0.55))
                                }
                            VStack(alignment: .leading, spacing: 1) {
                                Text(z.name).font(.subheadline.weight(.semibold))
                                Text(Self.load(z)).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text("\(z.range) m/s")
                                .font(.footnote.weight(.semibold))
                                .monospacedDigit()
                                .lineLimit(1)
                                .foregroundStyle(.secondary)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
            }
            .padding(.vertical, 6)
        } header: {
            Text("Velocity zones")
        } footer: {
            Text("Based on each rep's mean concentric velocity. Typical bench-press ranges — your own load–velocity profile on Trends is more precise.")
        }
    }

    private static func load(_ z: VelocityZone) -> String {
        switch z {
        case .maxStrength: "Near-max singles · 90%+ 1RM"
        case .strength: "Heavy sets · 80–90%"
        case .strengthSpeed: "Working sets · 65–80%"
        case .speedStrength: "Dynamic effort · 50–65%"
        case .speed: "Warm-ups · under 50%"
        }
    }

    private static func symbol(_ z: VelocityZone) -> String {
        switch z {
        case .maxStrength: "scalemass.fill"
        case .strength: "dumbbell.fill"
        case .strengthSpeed: "figure.strengthtraining.traditional"
        case .speedStrength: "bolt.fill"
        case .speed: "hare.fill"
        }
    }
}
