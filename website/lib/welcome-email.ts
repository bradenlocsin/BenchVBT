import { env, waitUntil } from "cloudflare:workers"

const RESEND = "https://api.resend.com/emails"

const subject = "You’re on the Repvel beta waitlist"
const text = `Thanks for joining the Repvel beta waitlist.

What happens next:
- When beta spots open, we’ll email an invitation to this address. Joining the waitlist doesn’t guarantee a spot.
- You’ll need an Apple Watch on watchOS 26 or later and an iPhone on iOS 26 or later.

Didn’t sign up, or want off the list? Email privacy@repvel.app from this address and we’ll remove it.

Repvel
https://repvel.app

You’re receiving this because this address was entered on the waitlist at repvel.app.`

const html = `<!doctype html><html lang="en"><body style="margin:0;padding:24px;background:#ffffff;color:#10161c;font:16px/1.6 -apple-system,BlinkMacSystemFont,'Segoe UI',sans-serif">
<div style="max-width:520px;margin:0 auto">
<p style="font-size:20px;font-weight:600;margin:0 0 16px">Thanks for joining the Repvel beta waitlist.</p>
<p style="margin:0 0 8px">What happens next:</p>
<ul style="margin:0 0 16px;padding-left:20px">
<li>When beta spots open, we’ll email an invitation to this address. Joining the waitlist doesn’t guarantee a spot.</li>
<li>You’ll need an Apple Watch on watchOS 26 or later and an iPhone on iOS 26 or later.</li>
</ul>
<p style="margin:0 0 16px">Didn’t sign up, or want off the list? Email <a href="mailto:privacy@repvel.app" style="color:#0b7a5a">privacy@repvel.app</a> from this address and we’ll remove it.</p>
<p style="margin:0 0 24px">Repvel<br><a href="https://repvel.app" style="color:#0b7a5a">repvel.app</a></p>
<p style="margin:0;font-size:13px;color:#5b6670">You’re receiving this because this address was entered on the waitlist at repvel.app.</p>
</div></body></html>`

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
