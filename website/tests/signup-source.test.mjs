import test from 'node:test'
import assert from 'node:assert/strict'
import { normalizeSource, sourceFromVisit } from '../lib/signup-source.ts'

test('labels are short, lowercase and free of paths or queries', () => {
  assert.equal(normalizeSource(' Reddit.com '), 'reddit.com')
  assert.equal(normalizeSource('www.YouTube.com'), 'youtube.com')
  assert.equal(normalizeSource('https://www.chatgpt.com/c/abc?q=bench'), 'chatgpt.com')
  assert.equal(normalizeSource('tik tok <script>'), 'tiktokscript')
  assert.equal(normalizeSource('x'.repeat(300)).length, 64)
  assert.equal(normalizeSource(''), null)
  assert.equal(normalizeSource('!!!'), null)
  assert.equal(normalizeSource(42), null)
  assert.equal(normalizeSource('not a url://'), null)
})

test('tagged links win over the referrer', () => {
  assert.equal(sourceFromVisit('https://repvel.app/?utm_source=chatgpt.com', 'https://chatgpt.com/'), 'chatgpt.com')
  assert.equal(sourceFromVisit('https://repvel.app/?ref=TikTok&utm_source=x', ''), 'tiktok')
})

test('referring sites are reduced to their domain', () => {
  assert.equal(sourceFromVisit('https://repvel.app/', 'https://www.reddit.com/r/weightroom/comments/1'), 'reddit.com')
  assert.equal(sourceFromVisit('https://repvel.app/', 'https://www.perplexity.ai/'), 'perplexity.ai')
})

test('own pages, missing or odd referrers count as direct', () => {
  assert.equal(sourceFromVisit('https://repvel.app/', ''), 'direct')
  assert.equal(sourceFromVisit('https://repvel.app/', 'https://www.repvel.app/privacy'), 'direct')
  assert.equal(sourceFromVisit('https://repvel.app/', 'android-app://com.google.android.gm/'), 'direct')
  assert.equal(sourceFromVisit('not a url', 'https://reddit.com/'), 'direct')
})
