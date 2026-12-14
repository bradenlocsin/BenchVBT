import { z } from "zod"
import { getDb } from "@/db"
import { signups } from "@/db/schema"

const submission = z.object({
  email: z.string().trim().max(254).email().toLowerCase(),
  company: z.string().optional(),
})

function result(status: number) {
  return Response.json({ ok: status === 200 }, { status, headers: { "Cache-Control": "no-store" } })
}

export async function POST(request: Request) {
  const origin = request.headers.get("Origin")
  const source = request.headers.get("Sec-Fetch-Site")
  if (source === "cross-site" || (origin && origin !== new URL(request.url).origin)) return result(403)
  if (request.headers.get("Content-Type")?.split(";")[0] !== "application/json") return result(415)
  if (Number(request.headers.get("Content-Length")) > 2048) return result(413)

  const parsed = submission.safeParse(await request.json().catch(() => null))
  if (!parsed.success) return result(400)
  if (parsed.data.company) return result(200)
  try {
    // Keep repeated submissions private. There is no public lookup route.
    await getDb().insert(signups).values({ email: parsed.data.email, joined: new Date() })
      .onConflictDoNothing().run()
    return result(200)
  } catch {
    // Neither emails nor database exceptions belong in client responses or logs.
    return result(503)
  }
}
