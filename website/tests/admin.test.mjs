import test from 'node:test'
import assert from 'node:assert/strict'
import { demoRows, groupFor, summarize } from '../scripts/admin/data.mjs'

test('sources fall into the right groups', () => {
  assert.equal(groupFor('chatgpt.com'), 'AI assistants')
  assert.equal(groupFor('gemini.google.com'), 'AI assistants')
  assert.equal(groupFor('google.com'), 'Search')
  assert.equal(groupFor('google.co.uk'), 'Search')
  assert.equal(groupFor('old.reddit.com'), 'Social and communities')
  assert.equal(groupFor('tiktok'), 'Social and communities')
  assert.equal(groupFor('direct'), 'Direct')
  assert.equal(groupFor(null), 'Not recorded')
  assert.equal(groupFor('notgoogle.example'), 'Other')
  assert.equal(groupFor('xbox.com'), 'Other')
})

test('summary counts recent signups, days and sources', () => {
  const now = new Date(2026, 11, 16, 15, 0).getTime()
  const at = (days, hours = 0) => Math.floor((now - days * 86400000 - hours * 3600000) / 1000)
  const rows = [
    { email: 'a@example.com', joined_at: at(0, 1), source: 'chatgpt.com' },
    { email: 'b@example.com', joined_at: at(2), source: 'reddit.com' },
    { email: 'c@example.com', joined_at: at(9), source: 'reddit.com' },
    { email: 'd@example.com', joined_at: at(40), source: null },
  ]
  const s = summarize(rows, now)
  assert.equal(s.total, 4)
  assert.equal(s.last24h, 1)
  assert.equal(s.last7d, 2)
  assert.equal(s.previous7d, 1)
  assert.equal(s.daily.length, 30)
  assert.equal(s.daily.at(-1).count, 1)
  assert.equal(s.daily.reduce((n, d) => n + d.count, 0), 3, 'the 40-day-old signup is outside the chart')
  assert.deepEqual(s.sources.map(x => [x.name, x.count]), [['reddit.com', 2], ['chatgpt.com', 1], ['not recorded', 1]])
  assert.deepEqual(s.groups.map(g => g.name), ['AI assistants', 'Social and communities', 'Not recorded'])
  assert.deepEqual(s.signups.map(r => r.email), ['a@example.com', 'b@example.com', 'c@example.com', 'd@example.com'])
})

test('demo rows are fictional', () => {
  const rows = demoRows()
  assert.ok(rows.length > 0)
  assert.ok(rows.every(row => row.email.endsWith('@example.com')))
})
