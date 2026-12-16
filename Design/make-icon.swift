// Build from the repository root:
// swiftc BenchVBTPhone/Design/RepvelMark.swift Design/make-icon.swift -o /tmp/repvel-icon
// /tmp/repvel-icon --assets
// /tmp/repvel-icon <out.png> [--dark] [--round] [--watch]
import AppKit
import CoreGraphics

@main
struct RepvelIcon {
    static let space = CGColorSpace(name: CGColorSpace.sRGB)!
    static let side: CGFloat = 1024

    static func render(dark: Bool = false, watch: Bool = false, round: Bool = false) throws -> Data {
        let alpha: CGImageAlphaInfo = round ? .premultipliedLast : .noneSkipLast
        let canvas = CGRect(x: 0, y: 0, width: side, height: side)
        guard let ctx = CGContext(data: nil, width: Int(side), height: Int(side), bitsPerComponent: 8,
                                  bytesPerRow: 0, space: space, bitmapInfo: alpha.rawValue) else {
            throw CocoaError(.fileWriteUnknown)
        }
        ctx.translateBy(x: 0, y: side)
        ctx.scaleBy(x: 1, y: -1)
        if round { ctx.addEllipse(in: canvas); ctx.clip() }

        func color(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor {
            CGColor(colorSpace: space, components: [r, g, b, a])!
        }
        // Leave all platform masking to the OS. --round is for checking the Watch crop.
        let base = dark ? color(0.012, 0.027, 0.044) : color(0.026, 0.061, 0.091)
        let light = dark ? color(0.039, 0.105, 0.133) : color(0.055, 0.162, 0.195)
        ctx.setFillColor(base)
        ctx.fill(canvas)
        let glow = CGGradient(colorsSpace: space, colors: [light, base] as CFArray, locations: [0, 1])!
        let source = CGPoint(x: 780, y: 95)
        ctx.drawRadialGradient(glow, startCenter: source, startRadius: 0, endCenter: source, endRadius: 940, options: [])

        let width: CGFloat = watch ? 628 : 674
        let height = width * RepvelMark.size.height / RepvelMark.size.width
        let rect = CGRect(x: (side - width) / 2 - 9, y: (side - height) / 2 - 26,
                          width: width, height: height)
        for i in RepvelMark.colors.indices {
            let bar = RepvelMark.bar(i, in: rect)
            let c = RepvelMark.colors[i]
            let top = color(c[0] + 0.08, c[1] + 0.065, min(1, c[2] + 0.09))
            let bottom = color(c[0] - 0.065, c[1] - 0.055, c[2] - 0.045)
            let fill = CGGradient(colorsSpace: space, colors: [top, bottom] as CFArray, locations: [0, 1])!
            ctx.saveGState()
            ctx.addPath(bar)
            ctx.clip()
            ctx.drawLinearGradient(fill, start: CGPoint(x: 460, y: rect.minY),
                                   end: CGPoint(x: 564, y: rect.maxY), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
            ctx.restoreGState()
        }
        guard let image = ctx.makeImage(),
              let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else {
            throw CocoaError(.fileWriteUnknown)
        }
        return png
    }

    static func main() throws {
        let args = CommandLine.arguments
        guard args.count >= 2 else { print("Pass --assets or an output PNG path."); exit(2) }
        func save(_ image: Data, _ path: String) throws {
            try image.write(to: URL(fileURLWithPath: path), options: .atomic)
        }
        if args[1] == "--assets" {
            let folder = "BenchVBTPhone/Resources/Assets.xcassets/AppIcon.appiconset/"
            let standard = try render()
            try save(standard, "Design/AppIcon-1024.png")
            try save(standard, folder + "icon.png")
            try save(render(dark: true), folder + "icon-dark.png")
            try save(render(watch: true), "BenchVBT/Assets.xcassets/AppIcon.appiconset/icon.png")
        } else {
            let round = args.contains("--round")
            try save(render(dark: args.contains("--dark"), watch: args.contains("--watch") || round,
                            round: round), args[1])
        }
    }
}
