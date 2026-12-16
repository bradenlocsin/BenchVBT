// Pure helpers for the local admin dashboard: grouping sources and
// summarizing waitlist rows. No network or database access here.

const AI = ['chatgpt.com', 'chat.openai.com', 'openai.com', 'perplexity.ai', 'claude.ai',
  'gemini.google.com', 'bard.google.com', 'copilot.microsoft.com', 'you.com', 'phind.com', 'meta.ai',
  'chatgpt', 'perplexity', 'claude', 'gemini', 'copilot']
const SEARCH = ['bing.com', 'duckduckgo.com', 'yahoo.com', 'ecosia.org', 'search.brave.com', 'startpage.com',
  'kagi.com', 'google', 'bing']
const SOCIAL = ['reddit.com', 'youtube.com', 'youtu.be', 'tiktok.com', 'instagram.com', 'facebook.com',
  'x.com', 'twitter.com', 't.co', 'threads.net', 'threads.com', 'linkedin.com', 'lnkd.in', 'discord.com',
  'producthunt.com', 'news.ycombinator.com', 'reddit', 'youtube', 'tiktok', 'instagram', 'facebook',
  'x', 'twitter', 'threads', 'linkedin', 'discord', 'producthunt']

export const GROUPS = ['AI assistants', 'Search', 'Social and communities', 'Direct', 'Other', 'Not recorded']

const matches = (source, list) => list.some(item => source === item || source.endsWith('.' + item))

export function groupFor(source) {
  if (!source) return 'Not recorded'
  if (source === 'direct') return 'Direct'
  if (matches(source, AI)) return 'AI assistants'
  // Any Google country domain (google.com, google.co.uk) except Gemini, caught above.
  if (/(^|\.)google\.[a-z.]+$/.test(source) || matches(source, SEARCH)) return 'Search'
  if (matches(source, SOCIAL)) return 'Social and communities'
  return 'Other'
}

const DAY = 86400000
const dayKey = date => {
  const d = new Date(date)
  return d.getFullYear() + '-' + String(d.getMonth() + 1).padStart(2, '0') + '-' + String(d.getDate()).padStart(2, '0')
}

// rows: [{ email, joined_at (seconds), source }]. Days use this Mac's time zone.
export function summarize(rows, now = Date.now(), days = 30) {
  const signups = rows
    .map(row => ({ email: row.email, joined: Number(row.joined_at) * 1000, source: row.source || null }))
    .sort((a, b) => b.joined - a.joined)
    .map(row => ({ ...row, group: groupFor(row.source) }))
  const within = ms => signups.filter(row => now - row.joined < ms).length

  const today = new Date(now)
  today.setHours(0, 0, 0, 0)
  const daily = []
  for (let i = days - 1; i >= 0; i--) {
    const start = new Date(today)
    start.setDate(today.getDate() - i)
    daily.push({ date: dayKey(start), count: 0 })
  }
  const byDay = new Map(daily.map(day => [day.date, day]))
  for (const row of signups) {
    const day = byDay.get(dayKey(row.joined))
    if (day) day.count++
  }

  const tally = key => {
    const counts = new Map()
    for (const row of signups) counts.set(row[key] ?? 'not recorded', (counts.get(row[key] ?? 'not recorded') ?? 0) + 1)
    return [...counts].map(([name, count]) => ({ name, count })).sort((a, b) => b.count - a.count || a.name.localeCompare(b.name))
  }
  const sources = tally('source').map(item => ({ ...item, group: groupFor(item.name === 'not recorded' ? null : item.name) }))
  const groups = GROUPS.map(name => ({ name, count: signups.filter(row => row.group === name).length }))
    .filter(group => group.count > 0)

  return {
    total: signups.length,
    last24h: within(DAY),
    last7d: within(7 * DAY),
    previous7d: signups.filter(row => now - row.joined >= 7 * DAY && now - row.joined < 14 * DAY).length,
    daily, sources, groups, signups,
  }
}

// Fictional rows for trying the dashboard without reading real signups.
export function demoRows(now = Date.now()) {
  const sources = ['chatgpt.com', 'reddit.com', 'reddit.com', 'tiktok', 'direct', 'direct', 'google.com',
    'perplexity.ai', 'youtube.com', 'instagram', 'producthunt.com', null, 'direct', 'claude.ai', 'bing.com']
  let seed = 7
  const random = () => (seed = (seed * 16807) % 2147483647) / 2147483647
  return Array.from({ length: 64 }, (_, i) => ({
    email: 'lifter' + String(i + 1).padStart(2, '0') + '@example.com',
    joined_at: Math.floor((now - Math.pow(random(), 1.6) * 34 * DAY) / 1000),
    source: sources[Math.floor(random() * sources.length)],
  }))
}
