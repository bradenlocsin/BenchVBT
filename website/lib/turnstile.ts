import { env } from "cloudflare:workers"

const SITEVERIFY = "https://challenges.cloudflare.com/turnstile/v0/siteverify"

// Unset TURNSTILE_SECRET means the check is off: signups still save, but no
// welcome email is sent, so an unprotected form can never mail strangers.
export function turnstileEnabled() {
  return !!env.TURNSTILE_SECRET
}

export async function passesTurnstile(token: string | undefined, ip: string | null) {
  if (!env.TURNSTILE_SECRET) return true
  if (!token) return false
  const form = new URLSearchParams({ secret: env.TURNSTILE_SECRET, response: token })
  if (ip) form.set("remoteip", ip)
  try {
    // TURNSTILE_VERIFY_URL exists only so local checks can use a fake service.
    const response = await fetch(env.TURNSTILE_VERIFY_URL || SITEVERIFY, {
      method: "POST", body: form, signal: AbortSignal.timeout(5000),
    })
    const result: unknown = await response.json()
    return !!result && typeof result === "object" && "success" in result && result.success === true
  } catch {
    return false
  }
}
