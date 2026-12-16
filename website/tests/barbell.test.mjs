import test from 'node:test'
import assert from 'node:assert/strict'
import { platesFor, transition, seats, specs, bar } from '../components/barbell/plates.ts'
import { plates } from '../lib/velocity.ts'

test('plates per side match the loading table', () => {
  const table = {
    45: [], 50: [2.5], 55: [5], 65: [10], 95: [25], 135: [45], 155: [45, 10], 185: [45, 25],
    205: [45, 25, 10], 225: [45, 45], 230: [45, 45, 2.5], 245: [45, 45, 10], 275: [45, 45, 25],
    315: [45, 45, 45], 405: [45, 45, 45, 45],
  }
  for (const [total, expected] of Object.entries(table)) assert.deepEqual(platesFor(Number(total)), expected, total)
  for (let total = 45; total <= 405; total += 5) {
    const side = platesFor(total)
    assert.equal(45 + 2 * side.reduce((a, b) => a + b, 0), total)
    assert.deepEqual(side, [...side].sort((a, b) => b - a))
    assert.deepEqual(side, plates(total))
  }
})

test('transitions keep the shared inner plates', () => {
  const t = (a, b) => transition(platesFor(a), platesFor(b))
  assert.deepEqual(t(225, 245), { keep: 2, remove: [], add: [10] })
  assert.deepEqual(t(185, 225), { keep: 1, remove: [25], add: [45] })
  assert.deepEqual(t(225, 315), { keep: 2, remove: [], add: [45] })
  assert.deepEqual(t(275, 185), { keep: 1, remove: [25, 45], add: [25] })
  assert.deepEqual(t(225, 230), { keep: 2, remove: [], add: [2.5] })
  assert.deepEqual(t(405, 45), { keep: 0, remove: [45, 45, 45, 45], add: [] })
})

test('plates touch the shoulder and each other and fit on the sleeve', () => {
  const stack = platesFor(405)
  const x = seats(stack)
  assert.equal(x[0], specs[45].thickness / 2)
  for (let i = 1; i < stack.length; i++)
    assert.ok(Math.abs(x[i] - x[i - 1] - (specs[stack[i]].thickness + specs[stack[i - 1]].thickness) / 2) < 1e-12)
  assert.ok(x.at(-1) + specs[45].thickness / 2 < bar.sleeveLength)
  for (const s of Object.values(specs)) assert.ok(bar.boreRadius > bar.sleeveRadius && s.hub > bar.boreRadius)
})
