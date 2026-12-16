// WebGL barbell renderer: one loaded end of an Olympic bar in a studio, with
// a small state machine that loads and unloads plates along the sleeve.
// React never renders per frame; the engine owns its own animation loop and
// stops it whenever nothing moves.
import * as THREE from "three"
import { bar, sharedPrefix, specs, type Weight } from "./plates"
import { capGeometry, collarGeometry, plateGeometry, shaftGeometry, sleeveGeometry, type PlateGeometry } from "./geometry"
import { brushed, endCap, knurl, plateFace, roughnessFrom, rubberGrain, sleeveGrooves, type FaceTextures } from "./textures"
import { studio } from "./environment"

export type View = { azimuth: number; elevation: number; fov: number }
export type EngineOptions = {
  reducedMotion?: boolean
  view?: Partial<View>
  onSettled?: (stack: Weight[]) => void
}

type Phase = "loading" | "seated" | "leaving" | "lifting"
type Plate = {
  w: Weight
  group: THREE.Group
  phase: Phase
  t: number        // seconds spent in the current phase
  x: number
  y: number
  roll: number     // rotation around the bar axis
  tilt: number     // rotation away from vertical, used while lifting off
  rest: number     // resting roll so lettering is never machine-perfect
  dir: number      // side the hand guides the plate from
  from: number
  to: number
  travel: number   // seconds of travel before contact
  settle: number
  speed: number    // outward speed when a removal clears the sleeve
  pull: number     // seconds of the initial separation when unloading
  entry: number    // x where the bore meets the sleeve end
  approach: number // seconds carried in toward the sleeve before entry
  v0: number       // carry speed, m/s
  vc: number       // speed left at contact, m/s
  slide: number    // seconds to slide off the sleeve when unloading
}

const deg = Math.PI / 180
const defaultView: View = { azimuth: 56, elevation: 12, fov: 17 }
const mass = (w: Weight) => ({ 45: 1, 25: 0.86, 10: 0.74, 5: 0.67, 2.5: 0.62 })[w]
const easeOut = (u: number, p = 3) => 1 - (1 - u) ** p
const liftTime = 0.34
// Visible bar travel during bench playback, in meters. Shorter than a real
// press so the plates stay large; timing still follows the simulated speed.
export const benchTravel = 0.12
const smooth = (u: number) => u * u * (3 - 2 * u)
type Ring = { mesh: THREE.Mesh; material: THREE.MeshBasicMaterial; t: number; delay: number; life: number; from: number; to: number; peak: number; active: boolean }
const clamp01 = (u: number) => Math.min(1, Math.max(0, u))

export class BarbellEngine {
  readonly renderer: THREE.WebGLRenderer
  private scene = new THREE.Scene()
  private camera = new THREE.PerspectiveCamera(17, 1, 0.05, 20)
  private assembly = new THREE.Group()
  private rack: Plate[] = []
  private lifting: Plate[] = []
  private pool = new Map<Weight, THREE.Group[]>()
  private parts = new Map<Weight, { geometry: PlateGeometry; rubber: THREE.Material; face: THREE.Material; textures: FaceTextures }>()
  private disposables: { dispose(): void }[] = []
  private target: Weight[] = []
  private clock = 0
  private lastRemoval = -1
  private jolt = { t: 1, amp: 0 }
  private lift = 1             // 1 at lockout, where plates load; 0 at the chest
  private settle?: { from: number; t: number; duration: number }
  private lockout = { at: -1, amp: 0 }  // damped settle after a press locks out
  private reach = 0            // 0 framed for loading, 1 for bench playback
  private reachGoal = 0
  private shots?: { load: { position: THREE.Vector3; target: THREE.Vector3 }; lift: { position: THREE.Vector3; target: THREE.Vector3 } }
  private rings: Ring[] = []
  private flash = 0
  private mint!: THREE.DirectionalLight
  private frame = 0
  private last = 0
  private running = false
  private settledReported = true
  private view: View
  private width = 1
  private height = 1
  timeScale = 1
  paused = false
  reducedMotion: boolean
  onSettled?: (stack: Weight[]) => void

  static async create(canvas: HTMLCanvasElement, options: EngineOptions = {}) {
    // Plate lettering uses the site typefaces; wait so the canvases can use them.
    await document.fonts.load('600 120px Geist').catch(() => undefined)
    return new BarbellEngine(canvas, options)
  }

  private constructor(canvas: HTMLCanvasElement, options: EngineOptions) {
    this.reducedMotion = !!options.reducedMotion
    this.onSettled = options.onSettled
    this.view = { ...defaultView, ...options.view }
    const renderer = new THREE.WebGLRenderer({ canvas, antialias: true, alpha: true, powerPreference: "high-performance" })
    renderer.setClearColor(0x000000, 0)
    renderer.outputColorSpace = THREE.SRGBColorSpace
    renderer.toneMapping = THREE.NeutralToneMapping
    renderer.toneMappingExposure = 1.22
    renderer.shadowMap.enabled = true
    // Variance shadows give the broad, soft falloff of a large softbox.
    renderer.shadowMap.type = THREE.VSMShadowMap
    this.renderer = renderer

    const env = studio(renderer)
    this.disposables.push(env)
    this.scene.environment = env.texture
    this.scene.environmentIntensity = 0.95
    this.lights()
    this.buildBar()
    this.buildRings()
    this.scene.add(this.assembly)
  }

  private lights() {
    const key = new THREE.DirectionalLight("#ffffff", 2.6)
    key.position.set(0.7, 1.9, 1.3)
    key.castShadow = true
    key.shadow.mapSize.set(2048, 2048)
    key.shadow.bias = -0.0002
    key.shadow.normalBias = 0.0015
    key.shadow.radius = 14
    key.shadow.blurSamples = 20
    const cam = key.shadow.camera
    cam.left = -0.45; cam.right = 0.65; cam.top = 0.4; cam.bottom = -0.4; cam.near = 0.5; cam.far = 4
    key.target.position.set(0.12, 0, 0)
    const rim = new THREE.DirectionalLight("#bcdcff", 2.2)
    rim.position.set(-1.2, 0.9, -1.4)
    const mint = new THREE.DirectionalLight("#5bf0be", 0.16)
    this.mint = mint
    mint.position.set(-0.6, -0.4, -1.4)
    const fill = new THREE.HemisphereLight("#c9cccf", "#0d0e10", 0.42)
    this.scene.add(key, key.target, rim, mint, fill)
  }

  private keep<T extends { dispose(): void }>(item: T) { this.disposables.push(item); return item }

  private buildBar() {
    const grooves = this.keep(sleeveGrooves())
    grooves.repeat.set(1, 7)
    grooves.wrapS = grooves.wrapT = THREE.RepeatWrapping
    const sleeveRough = this.keep(roughnessFrom(brushed(true), 0.15, 0.1, [2, 3]))
    const sleeve = this.keep(new THREE.MeshPhysicalMaterial({
      color: "#e4e7ea", metalness: 1, roughness: 1, roughnessMap: sleeveRough,
      normalMap: grooves, normalScale: new THREE.Vector2(0.07, 0.07),
    }))
    const collarMat = this.keep(new THREE.MeshPhysicalMaterial({ color: "#c3c8cd", metalness: 1, roughness: 0.27 }))
    const knurled = this.keep(knurl())
    knurled.wrapS = knurled.wrapT = THREE.RepeatWrapping
    knurled.repeat.set(56, 720)
    // Knurling reads at this distance as a matte, gritty band against the
    // polished steel, so the knurled shaft is rougher and a touch darker.
    const sharp = this.renderer.capabilities.getMaxAnisotropy()
    knurled.anisotropy = sharp
    grooves.anisotropy = sharp
    const shaftRough = this.keep(roughnessFrom(brushed(false), 0.64, 0.16, [1, 40]))
    const shaft = this.keep(new THREE.MeshPhysicalMaterial({
      color: "#a2a8ad", metalness: 1, roughness: 1, roughnessMap: shaftRough,
      normalMap: knurled, normalScale: new THREE.Vector2(1.15, 1.15),
    }))
    const capMap = this.keep(endCap())
    const cap = this.keep(new THREE.MeshPhysicalMaterial({ map: capMap, metalness: 0.75, roughness: 0.36 }))

    const sleeveParts = sleeveGeometry()
    const meshes: [THREE.BufferGeometry, THREE.Material][] = [
      [shaftGeometry(-1.4, -0.135), shaft],
      [collarGeometry(), collarMat],
      [sleeveParts.body, sleeve],
      [sleeveParts.end, collarMat],
      [capGeometry(), cap],
    ]
    for (const [geometry, material] of meshes) {
      this.keep(geometry)
      const mesh = new THREE.Mesh(geometry, material)
      mesh.castShadow = mesh.receiveShadow = true
      this.assembly.add(mesh)
    }
  }

  private plateParts(w: Weight) {
    let parts = this.parts.get(w)
    if (parts) return parts
    const spec = specs[w]
    const geometry = plateGeometry(spec)
    const grain = this.keep(rubberGrain())
    grain.wrapS = grain.wrapT = THREE.RepeatWrapping
    grain.repeat.set(Math.round(spec.radius * 360), 6)
    const tone = { 45: "#1f2123", 25: "#1e2023", 10: "#1d2023", 5: "#1f2122", 2.5: "#1e2021" }[w]
    const rubberProps = {
      metalness: 0, sheen: 0.32, sheenRoughness: 0.45, sheenColor: new THREE.Color("#4a4f53"),
      specularIntensity: 0.5, clearcoat: 0, envMapIntensity: 0.7,
    }
    const rubber = this.keep(new THREE.MeshPhysicalMaterial({
      ...rubberProps, color: tone, roughness: 0.7, normalMap: grain, normalScale: new THREE.Vector2(0.42, 0.42),
      vertexColors: true,
    }))
    const textures = plateFace(spec, geometry.faceInner, geometry.faceOuter)
    Object.values(textures).forEach(t => this.keep(t))
    const face = this.keep(new THREE.MeshPhysicalMaterial({
      ...rubberProps, color: "#ffffff", map: textures.map, roughness: 0.9, roughnessMap: textures.roughnessMap,
      normalMap: textures.normalMap, normalScale: new THREE.Vector2(1, 1),
    }))
    ;[geometry.rubber, geometry.face, geometry.hub].forEach(g => this.keep(g))
    parts = { geometry, rubber, face, textures }
    this.parts.set(w, parts)
    return parts
  }

  private hubMaterial?: THREE.Material
  private makePlate(w: Weight): THREE.Group {
    const reuse = this.pool.get(w)?.pop()
    if (reuse) return reuse
    const { geometry, rubber, face } = this.plateParts(w)
    this.hubMaterial ??= this.keep(new THREE.MeshPhysicalMaterial({ color: "#d3d7db", metalness: 1, roughness: 0.38 }))
    const group = new THREE.Group()
    for (const [g, m] of [[geometry.rubber, rubber], [geometry.face, face], [geometry.hub, this.hubMaterial]] as const) {
      const mesh = new THREE.Mesh(g, m)
      mesh.castShadow = mesh.receiveShadow = true
      group.add(mesh)
    }
    return group
  }

  private release(p: Plate) {
    this.assembly.remove(p.group)
    const list = this.pool.get(p.w) ?? []
    list.push(p.group)
    this.pool.set(p.w, list)
  }

  // Seat center for a plate at `index` among plates that stay on the bar.
  private seat(stack: Weight[], index: number) {
    let x = 0
    for (let i = 0; i < index; i++) x += specs[stack[i]].thickness
    return x + specs[stack[index]].thickness / 2
  }

  private plate(w: Weight, phase: Phase, x: number): Plate {
    const group = this.makePlate(w)
    this.assembly.add(group)
    const rest = (Math.random() - 0.5) * 7 * deg
    return {
      w, group, phase, t: 0, x, y: 0, roll: rest, tilt: 0, rest, dir: Math.random() < 0.5 ? -1 : 1,
      from: x, to: x, travel: 0, settle: 0, speed: 0, pull: 0, slide: 0, entry: 0, approach: 0, v0: 0, vc: 0,
    }
  }

  configure(options: { reducedMotion?: boolean; timeScale?: number }) {
    if (options.reducedMotion !== undefined) this.reducedMotion = options.reducedMotion
    if (options.timeScale !== undefined) this.timeScale = options.timeScale
  }

  /** Requested plates for one side, heaviest first. */
  setTarget(stack: Weight[]) {
    this.target = [...stack]
    this.settledReported = false
    if (this.reducedMotion) { this.setLift(1); this.snap(); return }
    // Plates only change at lockout: a lifted bar first returns there.
    if (this.lift < 1) this.toRest()
    this.start()
  }

  /** True once the plates on the sleeve match the requested stack. */
  get loaded() {
    return !this.busyPlates() && sharedPrefix(this.stack, this.target) === this.target.length && this.stack.length === this.target.length
  }

  /** Place the target stack immediately, for reduced motion or a reset. */
  snap(stack: Weight[] = this.target) {
    this.target = [...stack]
    for (const p of [...this.rack, ...this.lifting]) this.release(p)
    this.rack = []
    this.lifting = []
    this.target.forEach((w, i) => {
      const p = this.plate(w, "seated", this.seat(this.target, i))
      this.rack.push(p)
    })
    this.jolt = { t: 1, amp: 0 }
    this.pose()
    this.render()
    this.settledReported = false
    this.report()
  }

  /** Bar height during bench playback: 1 at lockout, 0 at the chest. */
  setLift(value: number) {
    this.settle = undefined
    const before = this.lift
    this.lift = clamp01(value)
    // A press arriving at lockout carries a little momentum: the bar rises a
    // fraction of a millimeter past it and settles. Lowering never does.
    if (before < 0.985 && this.lift >= 1 && !this.reducedMotion) {
      this.lockout = { at: performance.now(), amp: 0.0011 }
      this.start()
    }
    this.pose()
    if (!this.running) this.render()
  }

  private settling(now = performance.now()) {
    if (this.lockout.at < 0) return 0
    const t = (now - this.lockout.at) / 1000
    if (t > 0.42) { this.lockout.at = -1; return 0 }
    return this.lockout.amp * Math.exp(-t / 0.085) * Math.sin(t * Math.PI * 2 / 0.19)
  }

  /** Ease the bar back to lockout, where plates can be changed. */
  toRest() {
    if (this.lift >= 1) return
    if (this.reducedMotion) { this.setLift(1); return }
    this.settle = { from: this.lift, t: 0, duration: 0.3 + 0.3 * (1 - this.lift) }
    this.start()
  }

  /** Frame for loading, or pull back so a full press fits. */
  setPlayback(on: boolean) {
    this.reachGoal = on ? 1 : 0
    if (this.reducedMotion) { this.reach = this.reachGoal; this.placeCamera(); this.render(); return }
    this.start()
  }

  /** Visual counterpart of the watch feedback. A rep gets a faint ring at the
   *  sleeve; the target gets three mint pulses 0.45 s apart, matching the
   *  watch's strong pattern. */
  signal(kind: "rep" | "cue") {
    if (this.reducedMotion) return
    const seated = this.rack.filter(p => p.phase !== "leaving")
    const outer = seated[seated.length - 1]
    const face = outer ? outer.x + specs[outer.w].thickness / 2 + 0.003 : 0.004
    const radius = outer ? specs[outer.w].radius : bar.collarRadius
    const free = () => this.rings.find(r => !r.active)
    if (kind === "rep") {
      const r = free()
      if (r) Object.assign(r, { t: 0, delay: 0, life: 0.5, from: bar.sleeveRadius * 1.5, to: bar.sleeveRadius * 3.2, peak: 0.32, active: true })
      if (r) r.mesh.position.x = face
    } else {
      for (const delay of [0, 0.45, 0.9]) {
        const r = free()
        if (!r) break
        Object.assign(r, { t: 0, delay, life: 0.85, from: radius * 0.98, to: radius * 1.3, peak: 0.6, active: true })
        r.mesh.position.x = face
      }
      this.flash = 0
    }
    this.start()
  }

  private buildRings() {
    const geometry = this.keep(new THREE.RingGeometry(0.975, 1, 160))
    geometry.rotateY(Math.PI / 2)
    for (let i = 0; i < 6; i++) {
      const material = this.keep(new THREE.MeshBasicMaterial({
        color: "#5bf0be", transparent: true, opacity: 0, blending: THREE.AdditiveBlending, depthWrite: false, side: THREE.DoubleSide,
      }))
      const mesh = new THREE.Mesh(geometry, material)
      mesh.visible = false
      this.assembly.add(mesh)
      this.rings.push({ mesh, material, t: 0, delay: 0, life: 1, from: 1, to: 1, peak: 0, active: false })
    }
  }

  private animateRings(dt: number) {
    let glow = 0
    for (const r of this.rings) {
      if (!r.active) continue
      r.t += dt
      const u = (r.t - r.delay) / r.life
      if (u >= 1) { r.active = false; r.mesh.visible = false; continue }
      if (u < 0) { r.mesh.visible = false; continue }
      r.mesh.visible = true
      const size = r.from + (r.to - r.from) * easeOut(u, 2.2)
      r.mesh.scale.setScalar(size)
      r.material.opacity = r.peak * (1 - u) ** 2 * Math.min(1, u * 12)
      if (r.peak > 0.5) glow = Math.max(glow, (1 - u) ** 2 * Math.min(1, u * 10))
    }
    this.flash = glow
    this.mint.intensity = 0.16 + 1.1 * glow
  }

  setView(view: Partial<View>) {
    this.view = { ...this.view, ...view }
    this.frameCamera()
    this.render()
  }

  get stack() { return this.rack.filter(p => p.phase !== "leaving").map(p => p.w) }

  resize(width: number, height: number) {
    this.width = Math.max(1, width)
    this.height = Math.max(1, height)
    const cap = width < 700 ? 1.75 : 2
    this.renderer.setPixelRatio(Math.min(window.devicePixelRatio || 1, cap))
    this.renderer.setSize(this.width, this.height, false)
    this.frameCamera()
    this.render()
  }

  // Fit a region around the loaded end, so the composition holds from an
  // empty bar to four 45s and at any aspect ratio. Playback framing also
  // fits the bar at the bottom of a press.
  private frameCamera() {
    const { elevation, fov } = this.view
    const cam = this.camera
    cam.fov = fov
    cam.aspect = this.width / this.height
    cam.updateProjectionMatrix()
    // In portrait, look a little more down the sleeve so the end fits larger.
    const azimuth = this.view.azimuth - (cam.aspect < 1.3 ? 14 : 0)
    const dir = new THREE.Vector3(
      Math.cos(elevation * deg) * Math.cos(azimuth * deg),
      Math.sin(elevation * deg),
      Math.cos(elevation * deg) * Math.sin(azimuth * deg))
    // A 45 lb plate rim at the shoulder and at a three-plate depth, the
    // sleeve end, and enough shaft to read as a bar entering from the left.
    // Narrow screens trade shaft length for a larger plate.
    const shaft = cam.aspect < 1.3 ? -0.04 : cam.aspect < 1.7 ? -0.16 : -0.3
    const shape = (drop: number) => {
      const points: THREE.Vector3[] = [new THREE.Vector3(shaft, 0, 0), new THREE.Vector3(0.43, 0, 0)]
      for (const x of [0, 0.125]) for (let a = 0; a < 24; a++)
        points.push(new THREE.Vector3(x, Math.sin(a / 24 * Math.PI * 2) * 0.228, Math.cos(a / 24 * Math.PI * 2) * 0.228))
      if (drop) for (const p of [...points]) points.push(new THREE.Vector3(p.x, p.y - drop, p.z + drop * 0.15))
      return points
    }
    const fit = (corners: THREE.Vector3[], target: THREE.Vector3, limit = 0.84) => {
      let lo = 0.5, hi = 14
      for (let i = 0; i < 30; i++) {
        const d = (lo + hi) / 2
        cam.position.copy(target).addScaledVector(dir, d)
        cam.lookAt(target)
        cam.updateMatrixWorld()
        const fits = corners.every(c => {
          const p = c.clone().project(cam)
          return Math.abs(p.x) < 0.86 && Math.abs(p.y) < limit && p.z < 1
        })
        if (fits) hi = d; else lo = d
      }
      return { position: target.clone().addScaledVector(dir, hi), target }
    }
    const x = cam.aspect > 1.7 ? -0.1 : -0.045
    this.shots = {
      load: fit(shape(0), new THREE.Vector3(x, -0.005, 0)),
      lift: fit(shape(benchTravel), new THREE.Vector3(x, -0.005 - benchTravel / 2, benchTravel * 0.07), 0.95),
    }
    this.placeCamera()
  }

  private placeCamera() {
    if (!this.shots) return
    const k = smooth(this.reach)
    const { load, lift } = this.shots
    const target = load.target.clone().lerp(lift.target, k)
    this.camera.position.copy(load.position).lerp(lift.position, k)
    this.camera.lookAt(target)
    this.camera.updateMatrixWorld()
  }

  private start() {
    if (this.running) return
    this.running = true
    this.last = performance.now()
    this.frame = requestAnimationFrame(this.tick)
  }

  private tick = (now: number) => {
    const dt = Math.min(0.05, (now - this.last) / 1000)
    this.last = now
    if (!this.paused) this.advance(dt * this.timeScale)
    this.render()
    if (this.busy() && !this.paused) this.frame = requestAnimationFrame(this.tick)
    else { this.running = false; if (!this.busy()) this.report() }
  }

  /** Advance the simulation by a fixed time, for inspection while paused. */
  step(seconds: number) {
    for (let left = seconds; left > 1e-6; left -= 1 / 120) this.advance(Math.min(1 / 120, left))
    this.render()
  }

  private busyPlates() {
    return this.rack.some(p => p.phase !== "seated") || this.lifting.length > 0
  }

  private busy() {
    const committed = this.rack.filter(p => p.phase !== "leaving").map(p => p.w)
    return this.busyPlates() || this.jolt.t < 0.25 || !!this.settle || this.reach !== this.reachGoal || this.lockout.at >= 0
      || this.rings.some(r => r.active)
      || committed.length !== this.target.length || sharedPrefix(committed, this.target) !== this.target.length
  }

  private report() {
    if (this.settledReported) return
    this.settledReported = true
    this.onSettled?.(this.stack)
  }

  private advance(dt: number) {
    this.clock += dt
    if (this.settle) {
      const s = this.settle
      s.t += dt
      const u = clamp01(s.t / s.duration)
      this.lift = s.from + (1 - s.from) * smooth(u)
      if (u >= 1) { this.lift = 1; this.settle = undefined }
    }
    if (this.reach !== this.reachGoal) {
      const step = dt / 0.6
      this.reach = this.reachGoal > this.reach ? Math.min(this.reachGoal, this.reach + step) : Math.max(this.reachGoal, this.reach - step)
      this.placeCamera()
    }
    this.animateRings(dt)
    this.schedule()
    for (const p of this.rack) this.move(p, dt)
    for (const p of this.lifting) this.move(p, dt)
    this.constrain()
    // Plates that cleared the sleeve leave the rack and lift away.
    for (const p of [...this.rack]) {
      if (p.phase === "leaving" && p.x - specs[p.w].thickness / 2 > bar.sleeveLength + 0.012) {
        p.phase = "lifting"
        p.t = 0
        p.from = p.x
        this.rack.splice(this.rack.indexOf(p), 1)
        this.lifting.push(p)
      }
    }
    for (const p of [...this.lifting]) if (p.t > liftTime) {
      this.lifting.splice(this.lifting.indexOf(p), 1)
      this.release(p)
    }
    this.jolt.t += dt
    this.pose()
  }

  private schedule() {
    if (this.lift < 1) return
    const committed = this.rack.filter(p => p.phase !== "leaving")
    const weights = committed.map(p => p.w)
    const keep = sharedPrefix(weights, this.target)
    if (committed.length > keep) {
      if (this.clock - this.lastRemoval >= 0.075) {
        this.unload(committed[committed.length - 1])
        this.lastRemoval = this.clock
      }
      return
    }
    if (committed.length >= this.target.length) return
    // Never load while a plate is still on the sleeve axis on its way out,
    // or before a lifted plate is well clear of the incoming path.
    if (this.rack.some(p => p.phase === "leaving") || this.lifting.some(p => p.y < 0.47)) return
    const previous = committed[committed.length - 1]
    if (previous?.phase === "loading" && previous.t < previous.travel * 0.42) return
    this.load(this.target[committed.length], committed.length)
  }

  private load(w: Weight, index: number) {
    const spec = specs[w]
    const m = mass(w)
    const stack = [...this.rack.filter(p => p.phase !== "leaving").map(p => p.w), w]
    const to = this.seat(stack, index)
    // Carried in at a steady pace, then slid along the sleeve, braking into
    // contact. Heavier plates move a little slower. 45 lb: ~0.12 s approach,
    // ~0.3 s slide, ~0.13 s settle.
    const entry = bar.sleeveLength + spec.thickness / 2 + 0.002
    const from = entry + 0.17
    const p = this.plate(w, "loading", from)
    p.from = from
    p.to = to
    p.entry = entry
    p.approach = 0.085 + 0.035 * m
    p.v0 = (from - entry) / p.approach
    p.vc = 0.22 + 0.12 * m
    p.slide = (0.2 + 0.1 * m) * Math.sqrt(Math.max(0.05, entry - to) / 0.37)
    p.travel = p.approach + p.slide
    p.settle = 0.075 + 0.055 * m
    p.roll = p.rest + p.dir * 11 * deg
    this.rack.push(p)
  }

  private unload(p: Plate) {
    const spec = specs[p.w]
    const seated = p.phase === "seated" || (p.phase === "loading" && p.t >= p.travel)
    p.phase = "leaving"
    p.t = 0
    p.from = p.x
    p.pull = seated ? 0.07 + 0.03 * mass(p.w) : 0
    const clear = bar.sleeveLength + spec.thickness / 2 + 0.013
    const distance = Math.max(0, clear - (p.x + (seated ? 0.0022 : 0)))
    p.slide = 0.13 + Math.sqrt(distance) * 0.42 * (0.75 + 0.25 * mass(p.w))
    p.speed = 2 * distance / p.slide
    p.to = p.roll
  }

  private move(p: Plate, dt: number) {
    p.t += dt
    const spec = specs[p.w]
    if (p.phase === "loading") {
      if (p.t < p.travel) {
        if (p.t < p.approach) {
          // Carried toward the sleeve; the hand brings the bore onto the axis.
          const u = p.t / p.approach
          p.x = p.from - p.v0 * p.t
          const off = 1 - easeOut(u, 2)
          p.y = 0.007 * off
          p.tilt = 1.6 * deg * off
        } else {
          // Slides along the sleeve and brakes, keeping some speed for contact.
          const u = (p.t - p.approach) / p.slide
          const D = p.entry - p.to, m0 = p.v0 * p.slide, m1 = p.vc * p.slide
          const along = (u ** 3 - 2 * u * u + u) * m0 + (-2 * u ** 3 + 3 * u * u) * D + (u ** 3 - u * u) * m1
          p.x = p.entry - Math.min(D, along)
          p.y = 0
          p.tilt = 0
        }
        p.roll = p.rest + p.dir * 11 * deg * (1 - easeOut(p.t / p.travel, 1.7))
      } else {
        if (p.y !== 0 || p.tilt !== 0) { p.y = 0; p.tilt = 0 }
        const s = (p.t - p.travel) / p.settle
        if (s <= dt / p.settle + 1e-9) this.jolt = { t: 0, amp: 0.0009 * mass(p.w) }
        if (s >= 1) { p.phase = "seated"; p.x = p.to; p.roll = p.rest; p.tilt = 0; return }
        // A small recoil off the stack, a slight rock on the sleeve and a
        // damped twist as it beds in.
        const decay = Math.sin(Math.PI * s) * (1 - s)
        p.x = p.to + 0.0018 * mass(p.w) * decay
        p.tilt = -0.3 * deg * mass(p.w) * decay
        p.roll = p.rest - p.dir * 0.6 * deg * decay
      }
    } else if (p.phase === "leaving") {
      if (p.t < p.pull) {
        p.x = p.from + 0.0022 * easeOut(p.t / p.pull, 2)
      } else {
        const u = clamp01((p.t - p.pull) / p.slide)
        const start = p.from + (p.pull ? 0.0022 : 0)
        const clear = bar.sleeveLength + spec.thickness / 2 + 0.013
        p.x = start + (clear - start) * u ** 2 + (u >= 1 ? p.speed * (p.t - p.pull - p.slide) : 0)
        p.roll = p.to - p.dir * 9 * deg * u ** 1.5
      }
    } else if (p.phase === "lifting") {
      // Carried up and away once it is off the sleeve.
      const u = clamp01(p.t / liftTime)
      p.x = p.from + p.speed * liftTime * (u - 0.45 * u * u)
      p.y = 0.82 * u ** 1.4
      p.tilt = -7 * deg * u
    }
  }

  // Plates on the sleeve can never pass through each other.
  private constrain() {
    const r = this.rack
    for (let i = 1; i < r.length; i++) {
      if (r[i].phase !== "loading") continue
      const min = r[i - 1].x + (specs[r[i - 1].w].thickness + specs[r[i].w].thickness) / 2
      if (r[i].x < min) r[i].x = min
    }
    for (let i = r.length - 2; i >= 0; i--) {
      if (r[i].phase !== "leaving") continue
      const max = r[i + 1].x - (specs[r[i].w].thickness + specs[r[i + 1].w].thickness) / 2
      if (r[i].x > max) r[i].x = max
    }
  }

  private pose() {
    for (const p of [...this.rack, ...this.lifting]) {
      p.group.position.set(p.x, p.y, 0)
      p.group.rotation.set(p.roll, 0, p.tilt)
    }
    // Contact nudges the whole loaded end inward by a fraction of a millimeter.
    const tau = 0.028
    const k = this.jolt.t / tau
    const j = this.jolt.amp * k * Math.exp(1 - k)
    this.assembly.position.x = -j
    this.assembly.rotation.z = -j * 0.9
    // Bench path: mostly vertical, drifting slightly toward the lifter's feet
    // at the chest.
    const down = 1 - this.lift
    this.assembly.position.y = -down * benchTravel + this.settling()
    this.assembly.position.z = down * benchTravel * 0.15
    // The studio is close: as the bar travels, highlights slide around the
    // steel instead of staying painted on, as they would under distant light.
    this.scene.environmentRotation.x = down * 0.16
  }

  render() {
    this.renderer.render(this.scene, this.camera)
  }

  dispose() {
    cancelAnimationFrame(this.frame)
    this.running = false
    for (const d of this.disposables) d.dispose()
    this.renderer.dispose()
    // Free the context now; browsers cap live WebGL contexts per page.
    this.renderer.forceContextLoss()
  }
}
