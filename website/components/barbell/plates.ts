// Plate family and loading math for the barbell renderer. Units are meters.
// Visual modeling references, not manufacturing specifications.

export type Weight = 45 | 25 | 10 | 5 | 2.5

export type PlateSpec = {
  weight: Weight
  radius: number
  thickness: number
  rim: number      // radial width of the raised outer rim
  recess: number   // depth of the recessed face below the rim on each side
  hub: number      // radius of the steel center insert
}

export const bar = {
  weight: 45,
  shaftRadius: 0.0142,
  sleeveRadius: 0.025,
  sleeveLength: 0.415,
  boreRadius: 0.0257,
  collarRadius: 0.0385,
  collarThickness: 0.026,
} as const

export const specs: Record<Weight, PlateSpec> = {
  45: { weight: 45, radius: 0.225, thickness: 0.041, rim: 0.03, recess: 0.0055, hub: 0.047 },
  25: { weight: 25, radius: 0.175, thickness: 0.032, rim: 0.025, recess: 0.0045, hub: 0.043 },
  10: { weight: 10, radius: 0.13, thickness: 0.024, rim: 0.019, recess: 0.0035, hub: 0.04 },
  5: { weight: 5, radius: 0.105, thickness: 0.019, rim: 0.016, recess: 0.003, hub: 0.038 },
  2.5: { weight: 2.5, radius: 0.0825, thickness: 0.015, rim: 0.013, recess: 0.0025, hub: 0.036 },
}

export const minWeight = 45
export const maxWeight = 405

export const denominations: readonly Weight[] = [45, 25, 10, 5, 2.5]

/** Plates for one side of a symmetrically loaded 45 lb bar, heaviest first.
 *  Same greedy rule as `plates` in lib/velocity (checked in tests). */
export function platesFor(total: number): Weight[] {
  const clamped = Math.min(maxWeight, Math.max(minWeight, Math.round(total / 5) * 5))
  let side = (clamped - bar.weight) / 2
  const list: Weight[] = []
  for (const plate of denominations) while (side >= plate - 1e-9) { list.push(plate); side -= plate }
  return list
}

/** Length of the longest run of plates that both stacks share from the shoulder. */
export function sharedPrefix(a: readonly number[], b: readonly number[]) {
  let i = 0
  while (i < a.length && i < b.length && a[i] === b[i]) i++
  return i
}

/** Which plates leave (outermost first) and which load (innermost first). */
export function transition(from: readonly Weight[], to: readonly Weight[]) {
  const keep = sharedPrefix(from, to)
  return { keep, remove: from.slice(keep).reverse(), add: to.slice(keep) }
}

/** Center of each plate along the sleeve, measured from the shoulder face. */
export function seats(stack: readonly Weight[]) {
  let x = 0
  return stack.map(w => {
    const t = specs[w].thickness
    const center = x + t / 2
    x += t
    return center
  })
}
