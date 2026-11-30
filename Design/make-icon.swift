// Renders the BenchVBT app icon (1024×1024 PNG) with CoreGraphics.
//   swift Design/make-icon.swift <out.png> [--dark] [--round]
// --dark  : variant for iOS dark-mode icon (transparent-ish background per HIG → we keep it opaque but deeper)
// --round : preview with the watchOS circular mask applied (for checking only)
import AppKit
import CoreGraphics

let args = CommandLine.arguments
guard args.count >= 2 else { print("usage: make-icon.swift out.png [--dark] [--round]"); exit(2) }
let outPath = args[1]
let dark = args.contains("--dark")
let round = args.contains("--round")

let S: CGFloat = 1024
let cs = CGColorSpace(name: CGColorSpace.displayP3)!
// noneSkipLast = no alpha channel: the App Store rejects app icons that have one (ITMS-90717).
guard let ctx = CGContext(data: nil, width: Int(S), height: Int(S), bitsPerComponent: 8, bytesPerRow: 0,
                          space: cs, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { exit(1) }

func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor {
    CGColor(colorSpace: cs, components: [r, g, b, a])!
}
// Brand colours (match Theme.accent / accentSecondary).
let mint = rgb(0.18, 0.86, 0.62)
let blue = rgb(0.10, 0.62, 0.95)

// Flip to a top-left origin so the geometry below reads naturally.
ctx.translateBy(x: 0, y: S)
ctx.scaleBy(x: 1, y: -1)

if round {
    ctx.addEllipse(in: CGRect(x: 0, y: 0, width: S, height: S))
    ctx.clip()
}

// ── Background: deep navy with a soft radial glow behind the bar ──────────────
let bgTop = dark ? rgb(0.03, 0.05, 0.10) : rgb(0.06, 0.09, 0.17)
let bgBottom = dark ? rgb(0.01, 0.02, 0.05) : rgb(0.02, 0.04, 0.09)
let bg = CGGradient(colorsSpace: cs, colors: [bgTop, bgBottom] as CFArray, locations: [0, 1])!
ctx.drawLinearGradient(bg, start: CGPoint(x: 0, y: 0), end: CGPoint(x: 0, y: S), options: [])

let glow = CGGradient(colorsSpace: cs, colors: [rgb(0.18, 0.86, 0.62, 0.36), rgb(0.10, 0.62, 0.95, 0.0)] as CFArray,
                      locations: [0, 1])!
ctx.drawRadialGradient(glow, startCenter: CGPoint(x: 512, y: 400), startRadius: 0,
                       endCenter: CGPoint(x: 512, y: 400), endRadius: 470, options: [])

// Helper: fill a path with the mint→blue gradient along a direction.
func fillGradient(_ path: CGPath, from p0: CGPoint, to p1: CGPoint, colors: [CGColor]) {
    ctx.saveGState()
    ctx.addPath(path)
    ctx.clip()
    let g = CGGradient(colorsSpace: cs, colors: colors as CFArray, locations: nil)!
    ctx.drawLinearGradient(g, start: p0, end: p1, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    ctx.restoreGState()
}
func rounded(_ r: CGRect, _ radius: CGFloat) -> CGPath {
    CGPath(roundedRect: r, cornerWidth: radius, cornerHeight: radius, transform: nil)
}

// ── Speed streaks under the bar (motion = bar travelling up) ──────────────────
let barY: CGFloat = 392
let streaks: [(x: CGFloat, top: CGFloat, bottom: CGFloat, w: CGFloat)] = [
    (398, 470, 700, 40),
    (512, 462, 840, 50),
    (626, 470, 700, 40),
]
for s in streaks {
    let r = CGRect(x: s.x - s.w / 2, y: s.top, width: s.w, height: s.bottom - s.top)
    fillGradient(rounded(r, s.w / 2), from: CGPoint(x: s.x, y: s.top), to: CGPoint(x: s.x, y: s.bottom),
                 colors: [rgb(0.18, 0.86, 0.62, 0.95), rgb(0.10, 0.62, 0.95, 0.0)])
}

// ── Barbell ────────────────────────────────────────────────────────────────────
// Soft shadow under the whole barbell for depth.
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: 18), blur: 40, color: rgb(0, 0, 0, 0.45))
ctx.beginTransparencyLayer(auxiliaryInfo: nil)

// Bar (white, full width).
let white = rgb(0.97, 0.98, 1.0)
ctx.setFillColor(white)
ctx.addPath(rounded(CGRect(x: 150, y: barY - 17, width: 724, height: 34), 17))
ctx.fillPath()

// Plates: inner big plate, outer smaller plate, collar — mirrored.
struct Plate { var x0: CGFloat; var w: CGFloat; var h: CGFloat; var gradient: Bool }
let left: [Plate] = [
    Plate(x0: 196, w: 52, h: 214, gradient: true),   // outer plate
    Plate(x0: 258, w: 70, h: 310, gradient: true),   // inner plate
    Plate(x0: 336, w: 24, h: 104, gradient: false),  // collar
]
for p in left {
    for mirrored in [false, true] {
        let x = mirrored ? S - p.x0 - p.w : p.x0
        let r = CGRect(x: x, y: barY - p.h / 2, width: p.w, height: p.h)
        let path = rounded(r, min(p.w / 2, 22))
        if p.gradient {
            fillGradient(path, from: CGPoint(x: x, y: r.minY), to: CGPoint(x: x + p.w, y: r.maxY), colors: [mint, blue])
        } else {
            ctx.setFillColor(white)
            ctx.addPath(path)
            ctx.fillPath()
        }
    }
}
ctx.endTransparencyLayer()
ctx.restoreGState()

// Subtle top highlight on the plates for a premium finish.
for p in left where p.gradient {
    for mirrored in [false, true] {
        let x = mirrored ? S - p.x0 - p.w : p.x0
        let r = CGRect(x: x + 8, y: barY - p.h / 2 + 10, width: p.w - 16, height: p.h * 0.32)
        fillGradient(rounded(r, (p.w - 16) / 2), from: CGPoint(x: x, y: r.minY), to: CGPoint(x: x, y: r.maxY),
                     colors: [rgb(1, 1, 1, 0.28), rgb(1, 1, 1, 0)])
    }
}

// ── Write PNG (no alpha needed for iOS icons: flatten onto opaque) ──────────────
guard let img = ctx.makeImage() else { exit(1) }
let rep = NSBitmapImageRep(cgImage: img)
guard let png = rep.representation(using: .png, properties: [:]) else { exit(1) }
try png.write(to: URL(fileURLWithPath: outPath))
print("wrote \(outPath)")
