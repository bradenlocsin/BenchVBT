import SwiftUI
import VBTCore

/// The report face. The Story canvas provides its own border, backdrop and margins.
/// Intentionally excludes workout time, location, ID, health data and diagnostics.
struct StoryCard: View {
    let record: SetRecord
    let records: [PersonalBest]
    var sample = false
    private let muted = Theme.mist
    private let amber = Theme.amber
    private var speeds: [Double] { record.cleanMCVs }
    private var numbers: [Int] { record.cleanIndices.map { $0 + 1 } }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                BrandMark().frame(width: 27, height: 22)
                Text("Repvel").font(.system(size: 21, weight: .bold, design: .rounded)).tracking(-0.6)
                Spacer()
                Text(sample ? "SAMPLE" : "SET REPORT").font(.system(size: 9, weight: .bold)).tracking(1.5)
                    .foregroundStyle(muted)
            }
            Spacer(minLength: 12)
            Text(record.exercise.name.uppercased())
                .font(.system(size: 16, weight: .bold, design: .rounded)).tracking(1.5)
                .foregroundStyle(Theme.mint).lineLimit(1).minimumScaleFactor(0.7)
            SetHeadline(weight: record.weightLb, reps: record.reps, size: 68)
            if !record.outcomeSummary.isEmpty {
                Text(record.outcomeSummary).font(.system(size: 12, weight: .semibold)).foregroundStyle(amber)
            }
            Spacer(minLength: 12)
            if !speeds.isEmpty {
                HStack {
                    Text("REP SPEED").tracking(1.2)
                    Spacer()
                    Text("\(speeds.count) measured · m/s")
                }.font(.system(size: 11, weight: .semibold)).foregroundStyle(muted)
                bars.frame(height: 136).padding(.top, 6)
                HStack(spacing: 8) {
                    metric("BEST SPEED", Fmt.mcv(speeds.max()), "m/s", tint: Theme.mint)
                    metric("FINAL LOSS", Fmt.percent(record.velocityLossPercent), "", tint: .white)
                }.padding(.top, 12)
            } else {
                Rectangle().fill(.white.opacity(0.16)).frame(height: 1).padding(.bottom, 20)
                metric("VOLUME", Fmt.volume(record.volumeLb), "lb", tint: Theme.mint)
                Text(record.reps == 0 ? "No unassisted completions" : record.isManualEntry ? "Logged by hand" : "No measured speed")
                    .font(.system(size: 15, weight: .medium)).foregroundStyle(muted).padding(.top, 8)
            }
            Spacer(minLength: 14)
            if !records.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 5) {
                        Image(systemName: "trophy.fill")
                        Text(records.count == 1 ? "PERSONAL BEST" : "PERSONAL BESTS").tracking(1)
                    }.font(.system(size: 11, weight: .heavy)).foregroundStyle(amber)
                    ForEach(records, id: \.self) { item in
                        HStack {
                            Text(item.title)
                            Spacer()
                            Text(item.value)
                        }.font(.system(size: 13, weight: .semibold))
                    }
                }
                .padding(12).background(amber.opacity(0.09), in: RoundedRectangle(cornerRadius: 13))
            } else if let rep = record.targetEvent.firstRep, !record.targetEvent.isEstimate {
                Label("Target reached on \(record.edits == nil ? "rep" : "detection") \(rep)", systemImage: "flag.fill")
                    .font(.system(size: 14, weight: .bold, design: .rounded)).foregroundStyle(amber)
            } else {
                HStack {
                    Text("SET VOLUME").tracking(1)
                    Spacer()
                    Text("\(Fmt.volume(record.volumeLb)) lb")
                }.font(.system(size: 13, weight: .bold, design: .rounded)).foregroundStyle(muted)
                    .opacity(speeds.isEmpty ? 0 : 1)
            }
            Spacer(minLength: 12)
            Rectangle().fill(.white.opacity(0.16)).frame(height: 1)
            Text("REPVEL   /   VELOCITY-BASED TRAINING")
                .font(.system(size: 9, weight: .medium)).tracking(1.2).foregroundStyle(muted).padding(.top, 14)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 24).padding(.vertical, 24)
        .frame(width: StoryLayout.face.width, height: StoryLayout.face.height)
        .background { ReportBackground() }
        .clipped().environment(\.colorScheme, .dark).environment(\.dynamicTypeSize, .large)
    }

    private func metric(_ label: String, _ value: String, _ unit: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.system(size: 10, weight: .bold)).tracking(1.1).foregroundStyle(muted)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(value).font(.system(size: 36, weight: .bold, design: .rounded)).foregroundStyle(tint)
                Text(unit).font(.system(size: 13, weight: .semibold)).foregroundStyle(muted)
            }.lineLimit(1).minimumScaleFactor(0.65)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private var bars: some View {
        let speeds = self.speeds
        let numbers = self.numbers
        let top = max(speeds.max() ?? 0, 0.001)
        let firstBest = speeds.firstIndex(of: top)
        let event = record.targetEvent
        let step = max(1, Int(ceil(Double(speeds.count) / 10)))
        return ZStack(alignment: .bottom) {
            VStack(spacing: 0) {
                ForEach(0..<4) { index in
                    Rectangle().fill(.white.opacity(index == 3 ? 0.24 : 0.09)).frame(height: 1)
                    if index < 3 { Spacer() }
                }
            }.padding(.top, 22).padding(.bottom, 19)
            HStack(alignment: .bottom, spacing: speeds.count > 100 ? 0 : (speeds.count > 25 ? 1 : 4)) {
                ForEach(speeds.indices, id: \.self) { i in
                    let speed = speeds[i]
                    let crossing = numbers[i] == event.firstRep && !event.isEstimate
                    let best = i == firstBest
                    VStack(spacing: 4) {
                        if speeds.count <= 8 {
                            Text(Fmt.mcv(speed)).font(.system(size: 11, weight: .semibold, design: .rounded))
                                .monospacedDigit().foregroundStyle(best ? Theme.mint : .white)
                        }
                        RoundedRectangle(cornerRadius: speeds.count <= 15 ? 4 : 1, style: .continuous)
                            .fill(best ? Theme.mint : crossing ? amber : Theme.sky.opacity(0.74))
                            .frame(maxWidth: 45).frame(height: max(2, 94 * speed / top))
                        Text(i.isMultiple(of: step) && speeds.count <= 20 ? "\(numbers[i])" : "")
                            .font(.system(size: 10, weight: .medium, design: .rounded))
                            .foregroundStyle(muted).frame(height: 15)
                    }.frame(maxWidth: .infinity)
                }
            }
        }
    }

    @MainActor
    func renderFace() -> UIImage? {
        let renderer = ImageRenderer(content: self)
        renderer.scale = 3
        renderer.isOpaque = true
        renderer.proposedSize = ProposedViewSize(StoryLayout.face)
        return renderer.uiImage
    }

    @MainActor
    func render() -> UIImage? {
        renderFace().flatMap(StoryStage.export)
    }
}

/// The photo fills a 9:16 story. Only the inner report moves or carries text.
/// At full resolution the report has about 119 px of side space and 281 px above and below.
enum StoryLayout {
    static let canvas = CGSize(width: 360, height: 640)
    static let face = CGSize(width: 360, height: 580)
    static let fraction: CGFloat = 0.78

    static func tilt(_ distance: CGSize, width: CGFloat) -> CGSize {
        guard width > 0 else { return .zero }
        func normalized(_ value: CGFloat) -> CGFloat {
            min(1, max(-1, value / (width * 0.33)))
        }
        return CGSize(width: normalized(distance.width), height: normalized(distance.height))
    }
}

struct StoryStage: View {
    let report: UIImage
    var tilt: CGSize = .zero

    var body: some View {
        GeometryReader { bounds in
            let size = bounds.size
            let scale = size.width / StoryLayout.canvas.width
            let shape = RoundedRectangle(cornerRadius: 20 * scale, style: .continuous)
            let x = tilt.width
            let y = tilt.height
            let strength = min(1, abs(x) + abs(y))
            ZStack {
                Color(red: 0.018, green: 0.038, blue: 0.065)
                RadialGradient(colors: [Color(red: 0.035, green: 0.26, blue: 0.255), .clear],
                               center: UnitPoint(x: 0.9, y: 0.2), startRadius: 0, endRadius: size.width * 1.18)
                RadialGradient(colors: [Color(red: 0.07, green: 0.18, blue: 0.27), .clear],
                               center: UnitPoint(x: 0.06, y: 0.85), startRadius: 0, endRadius: size.width)
                Image(uiImage: report)
                    .resizable()
                    .frame(width: size.width * StoryLayout.fraction,
                           height: StoryLayout.face.height * scale * StoryLayout.fraction)
                    .overlay {
                        RadialGradient(colors: [.white.opacity(0.15 * strength), .clear],
                                       center: UnitPoint(x: 0.5 + 0.5 * x, y: 0.32 + 0.5 * y),
                                       startRadius: 0, endRadius: size.width * 0.8)
                    }
                    .clipShape(shape)
                    .overlay {
                        shape.strokeBorder(
                            LinearGradient(colors: [.white.opacity(0.33), .white.opacity(0.09), Theme.sky.opacity(0.32)],
                                           startPoint: .topLeading, endPoint: .bottomTrailing),
                            lineWidth: 0.8 * scale)
                    }
                    .shadow(color: .black.opacity(0.46), radius: 16 * scale, x: -7 * x * scale, y: (11 - 6 * y) * scale)
                    .rotation3DEffect(.degrees(13 * x), axis: (x: 0, y: 1, z: 0), perspective: 0.55)
                    .rotation3DEffect(.degrees(-8 * y), axis: (x: 1, y: 0, z: 0), perspective: 0.5)
            }.frame(width: size.width, height: size.height)
        }
    }

    /// The exported file is always flat, even while another finger is dragging.
    @MainActor
    static func export(_ report: UIImage) -> UIImage? {
        let size = StoryLayout.canvas
        let stage = StoryStage(report: report).frame(width: size.width, height: size.height)
        let renderer = ImageRenderer(content: stage)
        renderer.scale = 3
        renderer.isOpaque = true
        renderer.proposedSize = ProposedViewSize(size)
        return renderer.uiImage
    }
}
