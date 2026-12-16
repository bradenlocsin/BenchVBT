// Procedural canvas textures. Everything is drawn at runtime, so the renderer
// downloads no image assets.
import * as THREE from "three"
import type { PlateSpec } from "./plates"

type Canvas = HTMLCanvasElement
const make = (w: number, h = w): [Canvas, CanvasRenderingContext2D] => {
  const c = document.createElement("canvas")
  c.width = w
  c.height = h
  return [c, c.getContext("2d", { willReadFrequently: true })!]
}

let seed = 9187
const rand = () => (seed = (seed * 16807) % 2147483647) / 2147483647

/** Convert a grayscale height canvas into a tangent-space normal map. */
function normalFrom(height: Canvas, strength: number, wrap: boolean) {
  const { width: w, height: h } = height
  const src = height.getContext("2d")!.getImageData(0, 0, w, h).data
  const [out, ctx] = make(w, h)
  const img = ctx.createImageData(w, h)
  const at = (x: number, y: number) => {
    if (wrap) { x = (x + w) % w; y = (y + h) % h } else { x = Math.min(w - 1, Math.max(0, x)); y = Math.min(h - 1, Math.max(0, y)) }
    return src[(y * w + x) * 4] / 255
  }
  for (let y = 0; y < h; y++) for (let x = 0; x < w; x++) {
    const dx = (at(x + 1, y) - at(x - 1, y)) * strength
    const dy = (at(x, y + 1) - at(x, y - 1)) * strength
    const len = Math.hypot(dx, dy, 1)
    const i = (y * w + x) * 4
    img.data[i] = (-dx / len * 0.5 + 0.5) * 255
    // Canvas rows run downward while texture v runs upward.
    img.data[i + 1] = (dy / len * 0.5 + 0.5) * 255
    img.data[i + 2] = (1 / len * 0.5 + 0.5) * 255
    img.data[i + 3] = 255
  }
  ctx.putImageData(img, 0, 0)
  return out
}

function texture(c: Canvas, color: boolean, repeat?: [number, number]) {
  const t = new THREE.CanvasTexture(c)
  t.colorSpace = color ? THREE.SRGBColorSpace : THREE.NoColorSpace
  t.anisotropy = 8
  if (repeat) {
    t.wrapS = t.wrapT = THREE.RepeatWrapping
    t.repeat.set(...repeat)
  }
  t.needsUpdate = true
  return t
}

/** Fine tileable granules for the rubber coating. */
export function rubberGrain() {
  const [c, ctx] = make(256)
  ctx.fillStyle = "#808080"
  ctx.fillRect(0, 0, 256, 256)
  for (let i = 0; i < 9000; i++) {
    const v = 90 + rand() * 80
    ctx.fillStyle = `rgb(${v},${v},${v})`
    const x = rand() * 256, y = rand() * 256, r = 0.6 + rand() * 1.3
    for (const [ox, oy] of [[0, 0], [256, 0], [0, 256], [-256, 0], [0, -256]]) {
      ctx.beginPath(); ctx.arc(x + ox, y + oy, r, 0, Math.PI * 2); ctx.fill()
    }
  }
  return texture(normalFrom(c, 1.6, true), false)
}

/** Circumferential machining lines on the sleeve: a row pattern along the axis. */
export function sleeveGrooves() {
  const [c, ctx] = make(8, 512)
  for (let y = 0; y < 512; y++) {
    const fine = Math.sin(y / 512 * Math.PI * 2 * 64)
    const v = 128 + fine * 40 + (rand() - 0.5) * 30
    ctx.fillStyle = `rgb(${v},${v},${v})`
    ctx.fillRect(0, y, 8, 1)
  }
  const normal = normalFrom(c, 1.2, true)
  return texture(normal, false, [1, 1])
}

/** Brushed variation for roughness maps on steel, streaked along u. */
export function brushed(streakAlongU: boolean) {
  const [c, ctx] = make(512)
  ctx.fillStyle = "#808080"
  ctx.fillRect(0, 0, 512, 512)
  for (let i = 0; i < 2600; i++) {
    const v = 100 + rand() * 70
    ctx.strokeStyle = `rgba(${v},${v},${v},0.5)`
    ctx.lineWidth = 0.5 + rand()
    const p = rand() * 512, s = rand() * 512, len = 40 + rand() * 300
    ctx.beginPath()
    if (streakAlongU) { ctx.moveTo(s, p); ctx.lineTo(s + len, p) } else { ctx.moveTo(p, s); ctx.lineTo(p, s + len) }
    ctx.stroke()
  }
  return c
}

export function roughnessFrom(c: Canvas, base: number, spread: number, repeat: [number, number]) {
  // Remap the brushed canvas into a roughness range in the green channel.
  const ctx = c.getContext("2d")!
  const img = ctx.getImageData(0, 0, c.width, c.height)
  for (let i = 0; i < img.data.length; i += 4) {
    const v = (base + (img.data[i] / 255 - 0.5) * spread) * 255
    img.data[i] = img.data[i + 1] = img.data[i + 2] = v
  }
  const [out, octx] = make(c.width, c.height)
  octx.putImageData(img, 0, 0)
  return texture(out, false, repeat)
}

/** Diamond knurling as a repeating pyramid height field. */
export function knurl() {
  const n = 64
  const [c, ctx] = make(n)
  const img = ctx.createImageData(n, n)
  for (let y = 0; y < n; y++) for (let x = 0; x < n; x++) {
    const u = x / n, v = y / n
    const a = Math.abs(((u + v) % 1) - 0.5), b = Math.abs(((u - v + 1) % 1) - 0.5)
    const h = Math.min(a, b) * 2
    const value = Math.min(255, h * 330)
    const i = (y * n + x) * 4
    img.data[i] = img.data[i + 1] = img.data[i + 2] = value
    img.data[i + 3] = 255
  }
  ctx.putImageData(img, 0, 0)
  return texture(normalFrom(c, 5, true), false)
}

// Repvel mark: three rounded, slanted bars, from app/identity.tsx (108 × 90).
function mark(ctx: CanvasRenderingContext2D, x: number, y: number, size: number, fills: [string, string, string]) {
  ctx.save()
  ctx.translate(x, y)
  ctx.scale(size / 108, size / 108)
  ctx.translate(-54, -45)
  ctx.transform(1, 0, -0.18, 1, 16.2, 0)
  const bars: [number, number, number][] = [[1, 44, 46], [34, 22, 68], [67, 0, 90]]
  bars.forEach(([bx, by, bh], i) => {
    ctx.fillStyle = fills[i]
    ctx.beginPath()
    ctx.roundRect(bx, by, 25, bh, 12.5)
    ctx.fill()
  })
  ctx.restore()
}

type Run = { text: string; font: string; spacing: number }

/** Text centered on a circle. Upper text reads clockwise with letters standing
 *  outward. Lower text reads left to right with tops toward the center. */
function arcText(ctx: CanvasRenderingContext2D, runs: Run[], cx: number, cy: number, radius: number,
  center: number, lower: boolean) {
  const glyphs = runs.flatMap(run => [...run.text].map(ch => {
    ctx.font = run.font
    return { ch, font: run.font, width: ctx.measureText(ch).width, spacing: run.spacing }
  }))
  const total = glyphs.reduce((sum, g, i) => sum + g.width + (i < glyphs.length - 1 ? g.spacing : 0), 0)
  const dir = lower ? -1 : 1
  let angle = center - dir * total / 2 / radius
  ctx.textAlign = "center"
  ctx.textBaseline = "middle"
  for (const g of glyphs) {
    angle += dir * g.width / 2 / radius
    ctx.font = g.font
    ctx.save()
    ctx.translate(cx + Math.cos(angle) * radius, cy + Math.sin(angle) * radius)
    ctx.rotate(angle + (lower ? -Math.PI / 2 : Math.PI / 2))
    ctx.fillText(g.ch, 0, 0)
    ctx.restore()
    angle += dir * (g.width / 2 + g.spacing) / radius
  }
}

export type FaceTextures = { map: THREE.Texture; normalMap: THREE.Texture; roughnessMap: THREE.Texture }

/** Branded outer face of a plate, mapped onto a flat annulus whose UVs span
 *  a square of side 2 × outer radius. */
export function plateFace(spec: PlateSpec, inner: number, outer: number): FaceTextures {
  const size = spec.radius > 0.15 ? 2048 : 1024
  const px = size / 2 / outer
  const c = size / 2
  const r0 = inner * px, r1 = outer * px, mid = (r0 + r1) / 2, band = r1 - r0
  const label = String(spec.weight)
  const small = spec.weight <= 10

  // Three layers drawn with the same shapes: albedo, height and roughness.
  const layers = (["color", "height", "rough"] as const).map(kind => {
    const [canvas, ctx] = make(size)
    const tone = { color: "#1d1f21", height: "#5a5a5a", rough: "#d0d0d0" }[kind]
    ctx.fillStyle = tone
    ctx.fillRect(0, 0, size, size)

    // Raised lettering and marks share one routine. Paint differs per layer.
    const raised = (paint: string, draw: () => void) => {
      ctx.fillStyle = kind === "color" ? paint : kind === "height" ? "#c8c8c8" : "#a8a8a8"
      draw()
    }
    const sans = (weight: number, scale: number) => `${weight} ${Math.round(band * scale)}px Geist, Arial, sans-serif`
    raised("#3a3f44", () => arcText(ctx, [{ text: "REPVEL", font: sans(620, small ? 0.3 : 0.26), spacing: band * (small ? 0.08 : 0.1) }],
      c, c, mid, -Math.PI / 2, false))
    raised("#b7bcbf", () => arcText(ctx, [
      { text: label, font: sans(640, small ? 0.52 : 0.5), spacing: band * 0.02 },
      { text: " LB", font: sans(560, small ? 0.24 : 0.2), spacing: band * 0.02 },
    ], c, c, mid, Math.PI / 2, true))
    // Brand mark at nine o'clock with a mint inlay on the outer bar.
    if (kind === "color") mark(ctx, c - mid, c, band * (small ? 0.42 : 0.3), ["#2c3033", "#2c3033", "#3fbf98"])
    else raised("", () => mark(ctx, c - mid, c, band * (small ? 0.42 : 0.3), [ctx.fillStyle as string, ctx.fillStyle as string, ctx.fillStyle as string]))
    // A thin printed mint line just outside the raised inner ring.
    if (kind === "color") {
      ctx.strokeStyle = "rgba(70, 190, 155, 0.28)"
      ctx.lineWidth = Math.max(2, band * 0.022)
      ctx.beginPath(); ctx.arc(c, c, r0 + band * 0.07, 0, Math.PI * 2); ctx.stroke()
    }
    if (kind !== "rough") {
      // Soften shapes so raised edges read as molded bevels.
      const [soft, sctx] = make(size)
      sctx.filter = `blur(${size / 1400}px)`
      sctx.drawImage(canvas, 0, 0)
      ctx.clearRect(0, 0, size, size)
      ctx.drawImage(soft, 0, 0)
    }
    if (kind !== "rough") {
      // Granular rubber: tiny speckles in height, faint mottling in color.
      const n = size * size / (kind === "height" ? 90 : 160)
      for (let i = 0; i < n; i++) {
        const v = kind === "height" ? 70 + rand() * 50 : 24 + rand() * 12
        ctx.fillStyle = kind === "height" ? `rgba(${v},${v},${v},0.5)` : `rgba(${v},${v + 1},${v + 2},0.35)`
        ctx.fillRect(rand() * size, rand() * size, 1 + rand() * 1.5, 1 + rand() * 1.5)
      }
    }
    return canvas
  })
  return {
    map: texture(layers[0], true),
    normalMap: texture(normalFrom(layers[1], size / 700, false), false),
    roughnessMap: texture(layers[2], false),
  }
}

/** Dark anodized end cap with an engraved mark that shows bright steel. */
export function endCap() {
  const size = 512
  const [c, ctx] = make(size)
  const g = ctx.createRadialGradient(size / 2, size / 2, 0, size / 2, size / 2, size / 2)
  g.addColorStop(0, "#1a1d20")
  g.addColorStop(1, "#0f1113")
  ctx.fillStyle = g
  ctx.fillRect(0, 0, size, size)
  ctx.strokeStyle = "#24282c"
  ctx.lineWidth = 3
  for (const r of [0.86, 0.9]) { ctx.beginPath(); ctx.arc(size / 2, size / 2, size / 2 * r, 0, Math.PI * 2); ctx.stroke() }
  mark(ctx, size / 2, size / 2, size * 0.38, ["#8f979d", "#8f979d", "#5fcfa8"])
  return texture(c, true)
}
