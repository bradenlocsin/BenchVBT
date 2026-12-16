import { z } from "zod"
import { getDb } from "@/db"
import { signups } from "@/db/schema"
import { alertNewSignup } from "@/lib/signup-alert"

const submission = z.object({
  email: z.string().trim().max(254).email().toLowerCase(),
  company: z.string().optional(),
})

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
  if (!nativeForm && type !== "application/json") return result(415)
  if (Number(request.headers.get("Content-Length")) > 2048) return result(413)

  const data = nativeForm
    ? Object.fromEntries(new URLSearchParams(await request.text()))
    : await request.json().catch(() => null)
  const parsed = submission.safeParse(data)
  if (!parsed.success) return result(400)
  if (parsed.data.company) return result(200)
  try {
    // Keep repeated submissions private. There is no public lookup route.
    const saved = await getDb().insert(signups).values({ email: parsed.data.email, joined: new Date() })
      .onConflictDoNothing().run()
    // Repeats and bot submissions never reach this, so each person alerts once.
    if (saved.meta.changes > 0) alertNewSignup()
    return result(200)
  } catch {
    // Neither emails nor database exceptions belong in client responses or logs.
    return result(503)
  }
}
