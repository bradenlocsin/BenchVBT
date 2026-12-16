import { env, waitUntil } from "cloudflare:workers"
import { count } from "drizzle-orm"
import { getDb } from "@/db"
import { signups } from "@/db/schema"

// Pushes a phone notification to the owner after a new signup is saved. The
// alert carries the running total and how the visitor found the site (a
// cleaned domain or tag), never the visitor's address. It runs
// after the response, so a slow or failed push never affects the signup.
export function alertNewSignup(source: string | null) {
  const url = env.SIGNUP_ALERT_URL
  if (!url) return
  waitUntil((async () => {
    try {
      const total = await getDb().select({ n: count() }).from(signups).get()
      await fetch(url, {
        method: "POST",
        body: `Waitlist total: ${total?.n ?? "unknown"} · via ${source ?? "unknown"}`,
        headers: { Title: "New Repvel signup", Tags: "tada" },
        signal: AbortSignal.timeout(5000),
      })
    } catch {
      // A missed alert is acceptable. The signup is already stored.
    }
  })())
}
