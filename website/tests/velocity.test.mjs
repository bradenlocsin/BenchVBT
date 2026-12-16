import test from 'node:test'
import assert from 'node:assert/strict'
import { analyze, sample } from '../lib/velocity.ts'

test('demo values match the illustrated Story', () => {
  const report = analyze(sample, 20)
  assert.equal(report.reps.length, 10)
  assert.equal(report.best, .65)
  assert.equal(report.reps.find(r => r.speed === report.best).number, 2)
  assert.equal(Math.round(report.reps.at(-1).drop), 75)
  assert.equal(report.cue, 7)
})

test('the latest rep can reach the loss before the two-rep average does', () => {
  const report = analyze(sample, 20)
  assert.equal(Math.round(report.reps[5].drop), 20)
  assert.ok(report.reps[5].pairedDrop < 20)
  assert.equal(analyze(sample.slice(0,6), 20).cue, null)
  assert.equal(analyze([.5,.5,.3,.5], 30).cue, null)
  assert.equal(analyze([.5,.5,.32,.4], 20).cue, 4)
})

test('the best speed is evaluated only against reps completed at the time', () => {
  const report = analyze([.4,.4,.6,.48,.48], 20)
  assert.equal(report.reps[1].best, .4)
  assert.equal(report.reps[2].drop, 0)
  assert.equal(report.cue, 5)
  assert.equal(analyze([], 20).cue, null)
})

test('a threshold boundary remains inclusive for decimal input', () => {
  assert.equal(analyze([.5,.5,.3,.4], 20).cue, 3)
  assert.equal(analyze([.5,.4,.4], 20).cue, 3)
  assert.equal(analyze([.5,.4,.4], 21).cue, null)
})

test('all available thresholds return exactly one first cue, in order', () => {
  let last = 0
  for (let goal=15; goal<=40; goal++) {
    const {cue,reps} = analyze(sample, goal)
    assert.equal(reps.filter(rep => rep.cue).length, 1)
    assert.ok(cue >= last)
    assert.equal(cue, goal === 15 ? 6 : goal <= 30 ? 7 : goal <= 36 ? 8 : 9)
    last = cue
  }
})

import { simulate, timeline, plates, loadRange } from '../lib/velocity.ts'

test('a heavier load for the same max gives fewer, slower reps and an earlier cue', () => {
  const light = simulate(315, 190), heavy = simulate(315, 250)
  assert.ok(heavy.speeds.length < light.speeds.length)
  assert.ok(heavy.speeds[0] < light.speeds[0])
  assert.ok(heavy.reps.at(-1).top - heavy.reps.at(-1).up > light.reps[0].top - light.reps[0].up)
  assert.ok(analyze(heavy.speeds, 20).cue < analyze(light.speeds, 20).cue)
})

test('simulated sets repeat for a seed, vary between seeds and stay in range', () => {
  assert.deepEqual(simulate(275, 205, 3).speeds, simulate(275, 205, 3).speeds)
  const sets = [1, 2, 3, 4, 5].map(seed => simulate(275, 205, seed).speeds.join())
  assert.ok(new Set(sets).size > 1)
  for (let max = 135; max <= 405; max += 30) {
    const { low, high } = loadRange(max)
    for (const load of [low, high]) {
      const { speeds, reps, duration } = simulate(max, load, 7)
      assert.ok(speeds.length >= 1 && speeds.length <= 20)
      assert.ok(speeds.every(v => v >= .2 && v < 1.1))
      assert.ok(reps.every((r, i) => r.down < r.bottom && r.bottom < r.up && r.up < r.top && r.top < r.end && (!i || r.down === reps[i - 1].end)))
      assert.ok(duration > reps.at(-1).top)
    }
  }
})

test('a higher target moves the cue later or removes it', () => {
  const { speeds } = simulate(315, 225)
  let last = 0
  for (let goal = 15; goal <= 40; goal++) {
    const { cue } = analyze(speeds, goal)
    if (cue === null) { last = Infinity; continue }
    assert.ok(cue >= last)
    last = cue
  }
})

test('a single crossing can raise peak loss without triggering a strong tap', () => {
  const { speeds } = simulate(315, 280)
  const report = analyze(speeds, 35)
  assert.equal(Math.round(report.peak), 38)
  assert.equal(report.cue, null)
  assert.ok(report.reps.at(-1).pairedDrop < 35)
  assert.equal(analyze(speeds, 30).cue, 5)
  assert.equal(analyze([], 35).peak, 0)
})

test('plates per side add up to the load', () => {
  assert.deepEqual(plates(225), [45, 45])
  assert.deepEqual(plates(190), [45, 25, 2.5])
  assert.equal(plates(45).length, 0)
  assert.equal(timeline([]).duration, 0)
})

test('the reference set at 315 lb max and 225 lb stays the same', () => {
  const { speeds } = simulate(315, 225)
  const report = analyze(speeds, 20)
  assert.equal(speeds.length, 11)
  assert.equal(report.cue, 6)
  assert.equal(speeds[5], .47)
  assert.equal(Math.round(report.reps[5].drop), 23)
  assert.equal(analyze(speeds, 40).cue, 9)
})

test('changing the weight keeps the same lifter and moves the set smoothly', () => {
  for (const seed of [1, 2, 3, 4, 5]) for (const max of [185, 245, 315, 405]) {
    const { low, high } = loadRange(max)
    let before = null
    for (let load = low; load <= high; load += 5) {
      const set = simulate(max, load, seed)
      if (before) {
        assert.ok(set.speeds[0] <= before.speeds[0], `first rep at ${load} of ${max}, seed ${seed}`)
        assert.ok(set.speeds.length <= before.speeds.length, `reps at ${load} of ${max}, seed ${seed}`)
      }
      before = set
    }
  }
  assert.deepEqual(simulate(315, 205).speeds, simulate(315, 205).speeds)
  const set = simulate(315, 225).speeds.join()
  for (let goal = 15; goal <= 40; goal++) analyze(simulate(315, 225).speeds, goal)
  assert.equal(simulate(315, 225).speeds.join(), set)
})
