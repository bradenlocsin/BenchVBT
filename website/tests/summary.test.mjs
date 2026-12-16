import test from 'node:test'
import assert from 'node:assert/strict'
import { analyze, simulate, loadRange } from '../lib/velocity.ts'
import { outcome, suggestTarget, compareTargets, shownPercent, minTarget, maxTarget } from '../lib/summary.ts'

test('the reference set summary matches the simulation', () => {
  const { speeds } = simulate(315, 225)
  const result = outcome(speeds, 20)
  assert.equal(result.kind, 'cue')
  assert.equal(result.title, 'Your Watch would have tapped on rep 6.')
  assert.equal(result.detail, 'You completed 11 simulated reps. By rep 6, your speed had dropped 23% from your fastest rep.')
  assert.equal(suggestTarget(speeds, 20), 30)
  const { rows, note } = compareTargets(speeds, 20, 30)
  assert.deepEqual(rows, [{ target: 20, cue: 6 }, { target: 30, cue: 8 }])
  assert.match(note, /higher target moves the tap later/)
})

test('a single slow rep that misses the two-rep rule is explained, not counted', () => {
  const { speeds } = simulate(315, 280)
  const result = outcome(speeds, 35)
  assert.equal(result.kind, 'unmet')
  assert.equal(result.cue, null)
  assert.deepEqual(result.crossed, [5])
  assert.equal(result.detail, 'You completed 5 simulated reps. Rep 5 dropped 38%, but the average of reps 4 and 5 was 31%, so one slow rep didn’t set it off.')
  // The closest lower target that does tap, preferring a round number.
  assert.equal(suggestTarget(speeds, 35), 30)
  assert.equal(analyze(speeds, 30).cue, 5)

  const multiple = outcome([.5, .5, .3, .5, .3, .5], 30)
  assert.equal(multiple.kind, 'unmet')
  assert.deepEqual(multiple.crossed, [3, 5])
  assert.match(multiple.detail, /Reps 3 and 5 dropped past 30%, but each time/)
})

test('a set that never reaches the target reports its real peak', () => {
  const result = outcome([.5, .49, .44, .41], 20)
  assert.equal(result.kind, 'below')
  assert.equal(result.detail, 'You completed 4 simulated reps. Speed loss peaked at 18% on rep 4, short of your 20% target.')
  assert.equal(suggestTarget([.5, .49, .44, .41], 20), 15)
  assert.equal(suggestTarget([.5, .5, .5], 20), null)
  assert.equal(outcome([.5, .5], 20).detail, 'You completed 2 simulated reps without slowing down.')
  assert.equal(outcome([.5], 20).detail, 'You completed 1 simulated rep without slowing down.')
  assert.equal(outcome([], 20).kind, 'empty')
})

test('a miss never displays as reaching the target and a hit never below it', () => {
  assert.equal(shownPercent(19.6, 20), 19)
  assert.equal(shownPercent(20, 20), 20)
  assert.equal(shownPercent(20.4, 20), 20)
  assert.equal(shownPercent(35.6, 20), 36)
  // [.5,.5,.402,.402]: rep 3 drops 19.6%, below 20, so no rounding up to the target.
  assert.match(outcome([.5, .5, .402, .402], 20).detail, /peaked at 19%/)
})

test('the same cue at two targets is described as the same', () => {
  const speeds = [.6, .6, .2, .3]
  assert.equal(analyze(speeds, 20).cue, 3)
  assert.equal(analyze(speeds, 30).cue, 3)
  const { rows, note } = compareTargets(speeds, 20, 30)
  assert.deepEqual(rows.map(r => r.cue), [3, 3])
  assert.equal(note, 'Both targets tap on rep 3. That rep cleared both at once.')
  assert.equal(compareTargets([.5, .5, .33, .33], 40, 30).note, 'Only the 30% target taps on this set.')
})

test('summaries and suggestions hold across weights, maxes, days and targets', () => {
  for (const seed of [1, 2, 3, 4, 5, 6]) for (const max of [135, 225, 315, 405]) {
    const { low, high } = loadRange(max)
    for (let load = low; load <= high; load += 15) {
      const { speeds } = simulate(max, load, seed)
      for (let target = minTarget; target <= maxTarget; target += 5) {
        const result = outcome(speeds, target)
        const { cue, reps } = analyze(speeds, target)
        assert.equal(result.cue, cue)
        assert.equal(result.count, reps.length)
        assert.ok(result.detail.includes(`${reps.length} simulated rep`))
        if (cue !== null) {
          assert.equal(result.kind, 'cue')
          assert.ok(result.title.includes(`rep ${cue}.`))
          assert.ok(Number(result.detail.match(/dropped (\d+)%/)[1]) >= target)
        } else {
          assert.notEqual(result.kind, 'cue')
          assert.ok(!/tapped/.test(result.title))
        }
        const next = suggestTarget(speeds, target)
        if (next !== null) {
          assert.ok(next >= minTarget && next <= maxTarget && next !== target)
          if (cue === null) assert.notEqual(analyze(speeds, next).cue, null)
        }
      }
    }
  }
})

test('the last rep of the 260 lb example stays below a 39% target', () => {
  const { speeds } = simulate(295, 260)
  const { reps, cue } = analyze(speeds, 39)
  const last = reps.at(-1)
  assert.equal(cue, null)
  assert.equal(Math.round(last.drop), 39)
  assert.equal(shownPercent(last.drop, 39), 38)
  assert.match(outcome(speeds, 39).detail, /peaked at 38% on rep 5/)
})
