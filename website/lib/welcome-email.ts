import { env, waitUntil } from "cloudflare:workers"
import { welcomeEmail } from "../emails/welcome.ts"

const RESEND = "https://api.resend.com/emails"

async function idempotencyKey(email: string) {
  const digest = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(email))
  return "welcome-" + [...new Uint8Array(digest)].map(b => b.toString(16).padStart(2, "0")).join("").slice(0, 40)
}

// Sends one welcome email after a new signup is saved. It runs after the
// response, so the visitor sees the same result whether or not mail succeeds.
export function sendWelcomeEmail(email: string) {
  const key = env.RESEND_API_KEY
  if (!key) return
  waitUntil((async () => {
    try {
      // Branded HTML and plain-text parts; see emails/README.md.
      const { subject, html, text } = welcomeEmail()
      // RESEND_API_URL exists only so local checks can use a fake service.
      await fetch(env.RESEND_API_URL || RESEND, {
        method: "POST",
        headers: {
          Authorization: `Bearer ${key}`,
          "Content-Type": "application/json",
          // Resend drops a repeat with the same key, so a retry can't double-send.
          "Idempotency-Key": await idempotencyKey(email),
        },
        body: JSON.stringify({
          from: "Repvel <beta@repvel.app>", to: [email], reply_to: "beta@repvel.app",
          subject, text, html,
        }),
        signal: AbortSignal.timeout(8000),
      })
    } catch {
      // The signup is already stored. Never log the address.
    }
  })())
}
