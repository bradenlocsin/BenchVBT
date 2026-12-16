import { env } from "cloudflare:workers"
import { z } from "zod"
import { getDb } from "@/db"
import { signups } from "@/db/schema"
import { alertNewSignup } from "@/lib/signup-alert"
import { passesTurnstile, turnstileEnabled } from "@/lib/turnstile"
import { sendWelcomeEmail } from "@/lib/welcome-email"
import { normalizeSource } from "@/lib/signup-source"

const MAX_BODY = 4096

const submission = z.object({
  email: z.string().trim().max(254).email().toLowerCase(),
  company: z.string().max(200).optional(),
  // Cleaned below rather than rejected: a strange tag must never block a signup.
  source: z.string().max(200).optional(),
  "cf-turnstile-response": z.string().max(2048).optional(),
})

// Reads at most MAX_BODY bytes, even when a client omits Content-Length.
async function readBody(request: Request) {
  if (!request.body) return ""
  const reader = request.body.getReader()
  const chunks: Uint8Array[] = []
  let size = 0
  for (;;) {
    const { done, value } = await reader.read()
    if (done) break
    size += value.byteLength
    if (size > MAX_BODY) {
      await reader.cancel()
      return null
    }
    chunks.push(value)
  }
  const bytes = new Uint8Array(size)
  let offset = 0
  for (const chunk of chunks) { bytes.set(chunk, offset); offset += chunk.byteLength }
  return new TextDecoder().decode(bytes)
}

export async function POST(request: Request) {
  const type = request.headers.get("Content-Type")?.split(";")[0].trim()
  const nativeForm = type === "application/x-www-form-urlencoded"
  function result(status: number) {
    const headers = { "Cache-Control": "no-store", "X-Robots-Tag": "noindex" }
    if (!nativeForm) return Response.json({ ok: status === 200 }, { status, headers })

    // A form submitted before hydration must never put an email in the URL.
    const message = status === 200 ? "You’re on the waitlist."
      : status === 400 ? "Check your email address and try again."
      : "We couldn’t confirm your spot. Please try again."
    return new Response(`<!doctype html><html lang="en"><head><meta charset="utf-8">
      <meta name="viewport" content="width=device-width, initial-scale=1">
      <title>Repvel waitlist</title>
      <style>body{background:#080d12;color:#f4f8fb;font:1.1rem/1.6 system-ui;margin:15vh auto;padding:24px;max-width:36rem}a{color:#5bf0be}</style>
      </head><body><main><h1>${message}</h1>
      <a href="/#waitlist">Back to Repvel</a> · <a href="/support">Support</a></main></body></html>`,
      { status, headers: { ...headers, "Content-Type": "text/html; charset=utf-8" } })
  }
  const origin = request.headers.get("Origin")
  const source = request.headers.get("Sec-Fetch-Site")
  if (source === "cross-site" || (origin && origin !== new URL(request.url).origin)) return result(403)
  const ip = request.headers.get("CF-Connecting-IP")
  if (env.SIGNUP_LIMIT && !(await env.SIGNUP_LIMIT.limit({ key: ip ?? "unknown" })).success) return result(429)
  if (!nativeForm && type !== "application/json") return result(415)
  if (Number(request.headers.get("Content-Length")) > MAX_BODY) return result(413)

  const body = await readBody(request)
  if (body === null) return result(413)
  let data: unknown = null
  if (nativeForm) data = Object.fromEntries(new URLSearchParams(body))
  else try { data = JSON.parse(body) } catch { data = null }
  const parsed = submission.safeParse(data)
  if (!parsed.success) return result(400)
  if (parsed.data.company) return result(200)
  if (!(await passesTurnstile(parsed.data["cf-turnstile-response"], ip))) return result(403)
  try {
    // Keep repeated submissions private. There is no public lookup route.
    const source = normalizeSource(parsed.data.source)
    const saved = await getDb().insert(signups).values({ email: parsed.data.email, joined: new Date(), source })
      .onConflictDoNothing().run()
    // Repeats and bot submissions never reach this, so each person hears once.
    if (saved.meta.changes > 0) {
      alertNewSignup(source)
      // Mail only goes out behind the bot check, so the form can't mail strangers in bulk.
      if (turnstileEnabled()) sendWelcomeEmail(parsed.data.email)
    }
    return result(200)
  } catch {
    // Neither emails nor database exceptions belong in client responses or logs.
    return result(503)
  }
}
