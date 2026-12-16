// Turnstile site keys are public by design. repvel.app uses the real key; every
// other host (local, preview) uses Cloudflare's always-pass test key. The
// release script refuses to publish while the real key is still the test one.
export const TEST_TURNSTILE_SITE_KEY = "1x00000000000000000000AA"
export const TURNSTILE_SITE_KEY = "0x4AAAAAAGyK2iXmOrT0-z2L"

export function siteKeyFor(hostname: string) {
  return hostname === "repvel.app" ? TURNSTILE_SITE_KEY : TEST_TURNSTILE_SITE_KEY
}
