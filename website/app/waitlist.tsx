"use client"

import { useRef, useState, type FormEvent } from "react"
import { Check, LoaderCircle } from "lucide-react"
import { SiteLink } from "./identity"
import { Current } from "./current"

export function Waitlist({ motion }: { motion: boolean }) {
  const [state, setState] = useState<"ready" | "sending" | "saved" | "invalid" | "failed">("ready")
  const email = useRef<HTMLInputElement>(null)

  async function submit(e: FormEvent<HTMLFormElement>) {
    e.preventDefault()
    if (state === "sending") return
    const data = Object.fromEntries(new FormData(e.currentTarget))
    setState("sending")
    const abort = new AbortController()
    const timeout = window.setTimeout(() => abort.abort(), 12000)
    try {
      const response = await fetch("/api/waitlist", {
        method: "POST", headers: { "Content-Type": "application/json" },
        body: JSON.stringify(data), signal: abort.signal,
      })
      const result: unknown = await response.json().catch(() => null)
      if (response.ok && result && typeof result === "object" && "ok" in result && result.ok === true) setState("saved")
      else if (response.status === 400) { setState("invalid"); email.current?.focus() }
      else setState("failed")
    } catch { setState("failed") }
    finally { window.clearTimeout(timeout) }
  }
  return (
    <section id="waitlist" aria-labelledby="join-title" className="signup band">
      <Current motion={motion} />
      <div className="wrap reveal">
        <p className="eyebrow"><span className="signal"/>Early access</p>
        <h2 id="join-title">Try Repvel <em>on your wrist.</em></h2>
        {state === "saved" ? (
          <div className="saved" role="status">
            <p><Check size={20} /> You’re on the waitlist.</p>
            <p>We’ll email you when beta spots open.</p>
          </div>
        ) : (
          <>
            <p className="description">Join the beta waitlist. You’ll need watchOS 26+ and iOS 26+.</p>
            <form method="post" action="/api/waitlist" onSubmit={submit}>
              <label className="sr" htmlFor="email">Email address</label>
              <input ref={email} autoComplete="email" placeholder="Email address" type="email" name="email" id="email" required maxLength={254}
                aria-describedby="purpose" aria-invalid={state === "invalid"} onInput={() => {
                  if (state === "invalid" || state === "failed") setState("ready")
                }} readOnly={state === "sending"}/>
              <label className="catch" aria-hidden="true">Company<input name="company" type="text" tabIndex={-1} autoComplete="off"/></label>
              <button className="button primary" disabled={state === "sending"} type="submit">
                {state === "sending" ? <><LoaderCircle className="spin" size={16} />Joining…</> : "Join waitlist"}
              </button>
            </form>
            <p className="fineprint" id="purpose">We’ll only use your email to contact you about the Repvel beta. <SiteLink href="/privacy#website">Privacy policy</SiteLink></p>
            {state === "invalid" && <p role="alert">Check your email address and try again.</p>}
            {state === "failed" && <p role="alert">We couldn’t confirm your spot. Please try again or <SiteLink href="/support">contact support</SiteLink>.</p>}
          </>
        )}
      </div>
    </section>
  )
}
