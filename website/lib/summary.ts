// Plain-language takeaways for a finished simulated set. Every number comes
// from `analyze`, so the copy follows the same two-rep rule as the cue.
import { analyze } from "./velocity.ts"

export const minTarget = 15
export const maxTarget = 40

const reached = (value: number, target: number) => value >= target - 1e-10

/** A whole percent that never rounds a miss up onto the target. */
export function shownPercent(value: number, target: number) {
  const rounded = Math.round(value)
  return reached(value, target) ? Math.max(rounded, Math.ceil(target - 1e-10)) : Math.min(rounded, Math.ceil(target - 1e-10) - 1)
}

const reps = (n: number) => `${n} simulated ${n === 1 ? "rep" : "reps"}`
const list = (numbers: number[]) => numbers.length === 1 ? `Rep ${numbers[0]}`
  : `Reps ${numbers.slice(0, -1).join(", ")} and ${numbers.at(-1)}`

export type Outcome = {
  kind: "cue" | "unmet" | "below" | "empty"
  cue: number | null
  count: number
  /** Reps whose own loss reached the target, whether or not the pair did. */
  crossed: number[]
  title: string
  detail: string
}

export function outcome(speeds: readonly number[], target: number): Outcome {
  const report = analyze(speeds, target)
  const { cue } = report
  const count = report.reps.length
  const crossed = report.reps.filter(r => r.index > 0 && reached(r.drop, target)).map(r => r.number)
  if (!count) return { kind: "empty", cue, count, crossed, title: "No reps this set.", detail: "" }

  if (cue !== null) {
    const rep = report.reps[cue - 1]
    const soFar = rep.best < report.best ? " so far" : ""
    return {
      kind: "cue", cue, count, crossed,
      title: `Your Watch would have tapped on rep ${cue}.`,
      detail: `You completed ${reps(count)}. By rep ${cue}, your speed had dropped ${shownPercent(rep.drop, target)}% from your fastest rep${soFar}.`,
    }
  }
  if (crossed.length) {
    const last = report.reps[crossed.at(-1)! - 1]
    const why = crossed.length === 1
      ? `Rep ${last.number} dropped ${shownPercent(last.drop, target)}%, but the average of reps ${last.number - 1} and ${last.number} was ${shownPercent(last.pairedDrop, target)}%, so one slow rep didn’t set it off.`
      : `${list(crossed)} dropped past ${target}%, but each time the average of the last two reps stayed below it.`
    return { kind: "unmet", cue, count, crossed, title: "No strong tap this set.", detail: `You completed ${reps(count)}. ${why}` }
  }
  const peak = report.reps.reduce((top, r) => r.drop > top.drop ? r : top, report.reps[0])
  const detail = peak.drop > 0
    ? `You completed ${reps(count)}. Speed loss peaked at ${shownPercent(peak.drop, target)}% on rep ${peak.number}, short of your ${target}% target.`
    : `You completed ${reps(count)} without slowing down.`
  return { kind: "below", cue, count, crossed, title: "No strong tap this set.", detail }
}

/** A nearby target that teaches something about this set, or null.
 *  With a cue: prefer a target 10 points higher, then other nearby targets,
 *  choosing one that moves the cue when possible. Without one: the closest
 *  lower target that would have tapped, favoring multiples of five. */
export function suggestTarget(speeds: readonly number[], target: number): number | null {
  if (speeds.length < 2) return null
  const now = analyze(speeds, target).cue
  if (now === null) {
    let any: number | null = null
    for (let t = Math.ceil(target) - 1; t >= minTarget; t--) {
      if (analyze(speeds, t).cue === null) continue
      if (t % 5 === 0) return t
      any ??= t
    }
    return any
  }
  const options = [target + 10, target - 10, target + 5, target - 5].filter(t => t >= minTarget && t <= maxTarget)
  return options.find(t => analyze(speeds, t).cue !== now) ?? options[0] ?? null
}

export type Row = { target: number; cue: number | null }

/** Two targets on the same set, for a side-by-side comparison. */
export function compareTargets(speeds: readonly number[], before: number, after: number) {
  const rows: Row[] = [before, after].map(target => ({ target, cue: analyze(speeds, target).cue }))
  const [a, b] = rows
  const note = a.cue === b.cue
    ? a.cue === null ? "Neither target taps on this set." : `Both targets tap on rep ${a.cue}. That rep cleared both at once.`
    : a.cue === null || b.cue === null ? `Only the ${(a.cue === null ? b : a).target}% target taps on this set.`
    : `A ${b.target > a.target ? "higher" : "lower"} target moves the tap ${b.cue > a.cue ? "later" : "earlier"} in the set.`
  return { rows, note }
}
