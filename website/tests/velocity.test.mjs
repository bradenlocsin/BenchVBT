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
