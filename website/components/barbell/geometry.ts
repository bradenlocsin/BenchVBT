// Revolved profiles for the bar and plates. Profiles are drawn in (radius,
// axial) space and revolved around Y; meshes are then turned so the bar axis
// is world +X. Points run so that LatheGeometry's normals face outward.
import * as THREE from "three"
import { bar, type PlateSpec } from "./plates"

type P = [number, number]

/** Replace chosen corners of a polyline with circular fillets. */
function fillet(points: P[], radii: number[], segments = 5): THREE.Vector2[] {
  const out: THREE.Vector2[] = []
  points.forEach((p, i) => {
    const r = radii[i] ?? 0
    if (!r || i === 0 || i === points.length - 1) { out.push(new THREE.Vector2(...p)); return }
    const a = new THREE.Vector2(...points[i - 1]), b = new THREE.Vector2(...p), c = new THREE.Vector2(...points[i + 1])
    const u = a.clone().sub(b).normalize(), v = c.clone().sub(b).normalize()
    const angle = Math.acos(THREE.MathUtils.clamp(u.dot(v), -1, 1))
    const reach = Math.min(r / Math.tan(angle / 2), a.distanceTo(b) / 2, c.distanceTo(b) / 2)
    const start = b.clone().add(u.clone().multiplyScalar(reach))
    const end = b.clone().add(v.clone().multiplyScalar(reach))
    // Quadratic Bezier with the corner as control point approximates the arc.
    for (let s = 0; s <= segments; s++) {
      const t = s / segments
      out.push(new THREE.Vector2(
        (1 - t) ** 2 * start.x + 2 * (1 - t) * t * b.x + t * t * end.x,
        (1 - t) ** 2 * start.y + 2 * (1 - t) * t * b.y + t * t * end.y))
    }
  })
  return out
}

const lathe = (points: THREE.Vector2[], segments: number) => {
  const g = new THREE.LatheGeometry(points, segments)
  g.rotateZ(-Math.PI / 2)
  return g
}

export type PlateGeometry = {
  rubber: THREE.BufferGeometry
  face: THREE.BufferGeometry
  hub: THREE.BufferGeometry
  faceInner: number
  faceOuter: number
}

/** Rubber body with a raised rim, rounded edges, recessed faces and a raised
 *  inner ring. The outer recessed face is left open and filled by `face`, a
 *  flat annulus that carries the branding textures. */
export function plateGeometry(spec: PlateSpec): PlateGeometry {
  const { radius: R, thickness: T, rim, recess: d, hub } = spec
  const t = T / 2
  const rimIn = R - rim
  const ring = hub + Math.max(0.009, rim * 0.42)
  const ringTop = t - d * 0.3
  const draft = Math.min(0.006, rim * 0.22)
  const edge = Math.min(0.0105, t * 0.5)
  const profile: P[] = [
    [ring, t - d],
    [ring - 0.0025, ringTop],
    [hub, ringTop],
    [hub, -ringTop],
    [ring - 0.0025, -ringTop],
    [ring, -(t - d)],
    [rimIn, -(t - d)],
    [rimIn + draft, -t],
    [R - edge, -t],
    [R, -t + edge],
    [R, t - edge],
    [R - edge, t],
    [rimIn + draft, t],
    [rimIn, t - d],
  ]
  const radii = [0, 0.0012, 0, 0, 0.0012, 0.0015, 0.0018, 0.0014, edge * 0.9, edge * 0.9, edge * 0.9, edge * 0.9, 0.0014, 0]
  const segments = R > 0.15 ? 160 : 128
  const points = fillet(profile, radii, 6)
  const rubber = lathe(points, segments)
  // Baked cavity shading: the rounded edges that meet a neighboring plate
  // fall darker, so stacked black plates stay distinct.
  const shade = points.map(p => {
    if (p.x < R - edge * 1.6) return 1
    const s = THREE.MathUtils.smoothstep(Math.abs(p.y) / t, 0.45, 1)
    return 1 - 0.42 * s
  })
  const colors = new Float32Array(rubber.attributes.position.count * 3)
  for (let i = 0; i < colors.length / 3; i++) colors.fill(shade[i % points.length], i * 3, i * 3 + 3)
  rubber.setAttribute("color", new THREE.BufferAttribute(colors, 3))

  const face = new THREE.RingGeometry(ring, rimIn, segments, 1)
  // Plane normal +Z becomes +X; face sits on the outer recessed level.
  face.rotateY(Math.PI / 2)
  face.translate(t - d, 0, 0)

  // Turned steel insert: bore, chamfers and a shallow machined step on each face.
  const b = bar.boreRadius, c = 0.0014, h = hub + 0.0004, top = ringTop + 0.0006
  const step = (b + h) / 2
  const hubProfile: P[] = [
    [h, -top + c], [h, top - c], [h - c, top],
    [step + 0.001, top], [step, top - 0.0007], [b + c + 0.002, top - 0.0007], [b + c, top],
    [b, top - c], [b, -top + c], [b + c, -top],
    [b + c + 0.002, -top + 0.0007], [step, -top + 0.0007], [step + 0.001, -top],
    [h - c, -top], [h, -top + c],
  ]
  const hubGeometry = lathe(fillet(hubProfile, hubProfile.map(() => 0.0005), 3), 96)
  return { rubber, face, hub: hubGeometry, faceInner: ring, faceOuter: rimIn }
}

/** Shoulder, bushing and the short smooth shaft section next to it. The
 *  shoulder face that plates rest against sits at x = 0. */
export function collarGeometry() {
  const s = bar.shaftRadius, k = bar.collarRadius, w = bar.collarThickness
  const sleeve = bar.sleeveRadius
  const profile: P[] = [
    [s, -0.135],
    [s, -0.052],
    [s + 0.004, -0.049],
    [0.0262, -0.047],
    [0.0262, -0.0385],
    [0.0245, -0.0378],
    [0.0245, -0.0352],
    [0.0262, -0.0345],
    [0.0262, -w],
    [k - 0.003, -w],
    [k, -w + 0.003],
    [k, -0.003],
    [k - 0.003, 0],
    [sleeve + 0.001, 0],
    [sleeve, 0.001],
  ]
  const radii = [0, 0, 0.002, 0.001, 0.0006, 0.0003, 0.0003, 0.0006, 0.001, 0.0018, 0.0018, 0.0018, 0.0018, 0.0006, 0]
  return lathe(fillet(profile, radii, 5), 128)
}

/** Polished sleeve: a long body with evenly mapped UVs for the machining
 *  lines, plus a turned end with a chamfered rim and a recess for the cap. */
export function sleeveGeometry() {
  const r = bar.sleeveRadius, L = bar.sleeveLength
  const body = new THREE.CylinderGeometry(r, r, L - 0.0021, 128, 1, true)
  body.rotateZ(-Math.PI / 2)
  body.translate(0.0005 + (L - 0.0021) / 2, 0, 0)
  const profile: P[] = [
    [0.0195, L - 0.0035],
    [0.0215, L - 0.0035],
    [0.0228, L],
    [r - 0.0016, L],
    [r, L - 0.0016],
  ]
  const end = lathe(fillet(profile, [0, 0.0004, 0.0004, 0.0008, 0], 4).reverse(), 128)
  return { body, end }
}

export function shaftGeometry(from: number, to: number) {
  const g = new THREE.CylinderGeometry(bar.shaftRadius, bar.shaftRadius, to - from, 64, 1, true)
  g.rotateZ(-Math.PI / 2)
  g.translate((from + to) / 2, 0, 0)
  return g
}

export function capGeometry() {
  const g = new THREE.CircleGeometry(0.0196, 64)
  g.rotateY(Math.PI / 2)
  g.translate(bar.sleeveLength - 0.0034, 0, 0)
  return g
}
