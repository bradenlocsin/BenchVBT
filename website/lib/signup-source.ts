// How a waitlist visitor found the site, kept to a short label such as
// "reddit.com" or "tiktok". Never a full URL, path or query string, so it
// can't carry personal data from the page someone came from.

const MAX = 64

export function normalizeSource(raw: unknown): string | null {
  if (typeof raw !== "string") return null
  let text = raw.trim()
  // A full address shrinks to its domain, dropping any path or query.
  if (text.includes("://")) try { text = new URL(text).hostname } catch { return null }
  const label = text.toLowerCase().replace(/^www\./, "").replace(/[^a-z0-9._-]/g, "").slice(0, MAX)
  return label || null
}

// A tagged link (?ref= or ?utm_source=) wins over the referrer, because AI
// assistants and our own profile links tag their links. Otherwise use the
// referring site's domain. Visits from our own pages or with no referrer
// count as "direct".
export function sourceFromVisit(url: string, referrer: string): string {
  let page: URL
  try { page = new URL(url) } catch { return "direct" }
  const tagged = normalizeSource(page.searchParams.get("ref") ?? page.searchParams.get("utm_source"))
  if (tagged) return tagged
  try {
    const from = new URL(referrer)
    const host = from.hostname.replace(/^www\./, "")
    if ((from.protocol === "https:" || from.protocol === "http:") && host !== page.hostname.replace(/^www\./, "")) {
      return normalizeSource(host) ?? "direct"
    }
  } catch {}
  return "direct"
}
