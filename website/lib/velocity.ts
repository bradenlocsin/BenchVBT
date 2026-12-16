// Same ten speeds as the sample Story, in meters per second.
export const sample = [0.63, 0.65, 0.60, 0.56, 0.58, 0.52, 0.39, 0.41, 0.35, 0.16] as const

const loss = (best: number, speed: number) => best > 0 ? Math.max(0, (best - speed) / best * 100) : 0

// Match SetVelocityTracker in VBTCore. Both the current rep and the trailing
// pair must reach the chosen loss, relative to the fastest rep so far.
export function analyze(speeds: readonly number[], target: number) {
  let best = 0
  let cue: number | null = null
  const reps = speeds.map((speed, index) => {
    best = Math.max(speed, best)
    const drop = loss(best, speed)
    const mean = index ? (speed + speeds[index - 1]) / 2 : speed
    const pairedDrop = loss(best, mean)
    const reached = index > 0 && drop >= target - 1e-10 && pairedDrop >= target - 1e-10
    if (reached && cue === null) cue = index + 1
    return { speed, index, number: index + 1, best, drop, pairedDrop, mean, cue: cue === index + 1 }
  })
  const peak = reps.reduce((highest, rep) => Math.max(highest, rep.drop), 0)
  return { reps, cue, best, peak }
}

// Illustrative bench simulation for the website demo. A simplified model of a
// fictional lifter, not a prediction of anyone's strength or what is safe.
// First-rep speed falls roughly linearly with relative load toward about
// 0.17 m/s near a one-rep max. Reps available follow a Brzycki-shaped curve.
// Each set ends once the next rep would drop below 0.2 m/s.
export const nearMax = 0.17
const lastSpeed = 0.2
const barWeight = 45

function random(seed: number) {
  let a = seed >>> 0
  return () => {
    a = (a + 0x6d2b79f5) >>> 0
    let t = Math.imul(a ^ (a >>> 15), 1 | a)
    t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296
  }
}

export const loadRange = (max: number) => ({
  low: Math.ceil(max * 0.6 / 5) * 5,
  high: Math.floor(max * 0.9 / 5) * 5,
})

export function plates(load: number) {
  let side = Math.max(0, (load - barWeight) / 2)
  const list: number[] = []
  for (const plate of [45, 25, 10, 5, 2.5]) {
    while (side >= plate - 1e-9) { list.push(plate); side -= plate }
  }
  return list
}

// Seconds for each phase of every rep. A rep counts when the press reaches
// lockout. Slower presses take longer, and rest at lockout grows with fatigue.
export function timeline(speeds: readonly number[], travel = 0.4) {
  const first = speeds[0] ?? 1
  let t = 0.8
  const reps = speeds.map(speed => {
    const fatigue = Math.min(1, Math.max(0, 1 - speed / first))
    const down = t
    const bottom = down + 0.85 + 0.25 * fatigue
    const up = bottom + 0.12
    const top = up + travel / speed
    const end = top + 0.45 + 0.75 * fatigue
    t = end
    return { down, bottom, up, top, end }
  })
  const duration = reps.length ? reps[reps.length - 1].top + 0.7 : 0
  return { reps, duration }
}

// The lifter's day and rep-to-rep variation come from the seed alone, so
// changing the weight or max moves the whole set smoothly instead of drawing
// a different lifter. Seed 1 keeps the reference set: 315 lb max, 225 lb,
// 11 reps, first 20% cue on rep 6 at 0.47 m/s.
export function simulate(max: number, load: number, seed = 1) {
  const share = Math.min(0.95, Math.max(0.4, load / max))
  const next = random((seed - 1) * 7919 + 42)
  const day = next() - 0.5
  const dip = next()
  const noise = Array.from({ length: 20 }, () => next() - 0.5)
  const first = nearMax + (1 - share) * 1.55 + day * 0.04
  const capacity = Math.max(1.3, (37 - 36 * share) * (1 + day * 0.16))
  const speeds: number[] = []
  for (let i = 0; i < 20; i++) {
    const progress = Math.min(1.2, i / capacity)
    let speed = first - (first - nearMax) * progress ** 1.35 + noise[i] * 0.03
    if (i === 0) speed -= dip * 0.03
    speed = Math.round(speed * 100) / 100
    if (i > 0 && speed < lastSpeed) break
    speeds.push(Math.max(lastSpeed, speed))
  }
  return { max, load, seed, speeds, plates: plates(load), ...timeline(speeds) }
}
export type Simulation = ReturnType<typeof simulate>
