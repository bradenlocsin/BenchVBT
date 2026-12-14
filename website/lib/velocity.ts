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
  return { reps, cue, best }
}
