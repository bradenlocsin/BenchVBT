// Bar height through a simulated bench set: 1 at lockout, 0 at the chest.
// Each press reaches lockout exactly when the simulated timeline says it
// does, so the time over the press still matches its mean velocity. Only the
// shape of the press within that time changes with fatigue.
import type { Simulation } from "./velocity"

type Profile = Float32Array
const samples = 64
const smoothstep = (a: number, b: number, x: number) => {
  const u = Math.min(1, Math.max(0, (x - a) / (b - a)))
  return u * u * (3 - 2 * u)
}

// Integrate a speed curve into normalized position samples.
function integrate(speed: (u: number) => number): Profile {
  const out = new Float32Array(samples + 1)
  let total = 0, previous = speed(0)
  for (let i = 1; i <= samples; i++) {
    const next = speed(i / samples)
    total += (previous + next) / 2
    out[i] = total
    previous = next
  }
  for (let i = 1; i <= samples; i++) out[i] /= total
  return out
}

const read = (profile: Profile, u: number) => {
  const x = Math.min(1, Math.max(0, u)) * samples
  const i = Math.min(samples - 1, Math.floor(x))
  return profile[i] + (profile[i + 1] - profile[i]) * (x - i)
}

// Controlled lowering: ease in, hold a steady speed, brake into the chest.
const lowering = integrate(u => 0.04 + smoothstep(0, 0.28, u) * (1 - smoothstep(0.58, 1, u)))

// Pressing: a fresh rep drives hard off the chest and coasts into lockout. A
// tired rep starts with a push, slows through the middle, then grinds up.
const fresh = (u: number) => u ** 0.55 * (1 - u) ** 1.05
const tired = (u: number) => u ** 0.42 * (1 - u) ** 0.85 * (1 - 0.62 * Math.exp(-(((u - 0.47) / 0.13) ** 2)))
const pressCache = new Map<number, Profile>()
function press(fatigue: number) {
  const key = Math.round(fatigue * 40)
  let profile = pressCache.get(key)
  if (!profile) {
    const mix = smoothstep(0.12, 0.62, key / 40)
    profile = integrate(u => 0.02 + (1 - mix) * fresh(u) + mix * tired(u))
    pressCache.set(key, profile)
  }
  return profile
}

export function barHeight(set: Simulation, t: number) {
  const first = set.speeds[0] ?? 1
  for (let i = 0; i < set.reps.length; i++) {
    const rep = set.reps[i]
    if (t < rep.down) return 1
    if (t < rep.bottom) return 1 - read(lowering, (t - rep.down) / (rep.bottom - rep.down))
    if (t < rep.up) return 0
    if (t < rep.top) {
      const fatigue = Math.min(1, Math.max(0, 1 - set.speeds[i] / first))
      return read(press(fatigue), (t - rep.up) / (rep.top - rep.up))
    }
    if (t < rep.end) return 1
  }
  return 1
}

/** Reps that have reached lockout by time t. */
export const completedAt = (set: Simulation, t: number) => {
  let n = 0
  for (const rep of set.reps) if (rep.top <= t + 1e-9) n++
  return n
}
