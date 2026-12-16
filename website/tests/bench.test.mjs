import test from 'node:test'
import assert from 'node:assert/strict'
import { simulate } from '../lib/velocity.ts'
import { barHeight, completedAt } from '../lib/bench.ts'

test('each press leaves the chest and reaches lockout on the simulated schedule', () => {
  const set = simulate(315, 225)
  for (const rep of set.reps) {
    assert.equal(barHeight(set, rep.down - 1e-6), 1)
    assert.equal(barHeight(set, (rep.bottom + rep.up) / 2), 0)
    assert.ok(barHeight(set, rep.top - 1e-3) > 0.98)
    assert.equal(barHeight(set, rep.top + 1e-6), 1)
    let last = 0
    for (let u = 0; u <= 1; u += 0.02) {
      const h = barHeight(set, rep.up + (rep.top - rep.up) * u)
      assert.ok(h >= last - 1e-9, 'the press never moves down')
      last = h
    }
  }
  assert.equal(completedAt(set, set.reps[5].top), 6)
  assert.equal(completedAt(set, set.reps[5].top - 0.01), 5)
})

test('a tired press slows through the middle while a fresh press does not', () => {
  const set = simulate(315, 225)
  const middle = i => {
    const rep = set.reps[i]
    const at = u => barHeight(set, rep.up + (rep.top - rep.up) * u)
    return (at(0.55) - at(0.4)) / 0.15
  }
  assert.ok(middle(0) > 1, 'the first rep keeps its speed mid-press')
  assert.ok(middle(set.reps.length - 1) < 0.85, 'the last rep slows mid-press')
})
