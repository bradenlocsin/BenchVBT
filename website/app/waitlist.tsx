"use client"

import { useEffect, useRef, useState, type FormEvent } from "react"
import { Check, LoaderCircle } from "lucide-react"
import { SiteLink } from "./identity"
import { Current } from "./current"
import { siteKeyFor } from "@/lib/turnstile-key"
import { sourceFromVisit } from "@/lib/signup-source"

type Turnstile = {
  render(container: HTMLElement, options: Record<string, unknown>): string
  getResponse(widget: string): string | undefined
  reset(widget: string): void
  remove(widget: string): void
}
declare global {
  interface Window { turnstile?: Turnstile; onRepvelTurnstile?: () => void }
}

const TURNSTILE_SCRIPT = "https://challenges.cloudflare.com/turnstile/v0/api.js?render=explicit&onload=onRepvelTurnstile"

// Waits briefly for Cloudflare's bot check, which usually finishes invisibly.
async function turnstileToken(widget: string | null) {
  for (let waited = 0; waited < 6000; waited += 200) {
    const token = widget === null ? undefined : window.turnstile?.getResponse(widget)
    if (token) return token
    await new Promise(done => setTimeout(done, 200))
  }
  return undefined
}

export function Waitlist({ motion }: { motion: boolean }) {
  const [state, setState] = useState<"ready" | "sending" | "saved" | "invalid" | "failed">("ready")
  const email = useRef<HTMLInputElement>(null)
  const check = useRef<HTMLDivElement>(null)
  const widget = useRef<string | null>(null)
  const source = useRef("direct")
  const open = state !== "saved"

  // Remember the first real source this tab arrived with, so moving around
  // the page or reloading it doesn't turn a tagged visit into "direct".
  useEffect(() => {
    source.current = sourceFromVisit(location.href, document.referrer)
    try {
      const saved = sessionStorage.getItem("repvel-source")
      if (saved && saved !== "direct") source.current = saved
      else sessionStorage.setItem("repvel-source", source.current)
    } catch {}
  }, [])

  useEffect(() => {
    if (!open) return
    function render() {
      if (check.current && window.turnstile && widget.current === null) {
        widget.current = window.turnstile.render(check.current, {
          sitekey: siteKeyFor(location.hostname), action: "waitlist", appearance: "interaction-only", theme: "dark",
        })
      }
    }
    if (window.turnstile) render()
    else {
      window.onRepvelTurnstile = render
      if (!document.querySelector("script[data-turnstile]")) {
        const script = document.createElement("script")
        script.src = TURNSTILE_SCRIPT
        script.async = true
        script.dataset.turnstile = ""
        document.head.appendChild(script)
      }
    }
    return () => {
      if (widget.current !== null) window.turnstile?.remove(widget.current)
      widget.current = null
    }
  }, [open])

  async function submit(e: FormEvent<HTMLFormElement>) {
    e.preventDefault()
    if (state === "sending") return
    const data: Record<string, unknown> = Object.fromEntries(new FormData(e.currentTarget))
    data.source = source.current
    setState("sending")
    data["cf-turnstile-response"] = await turnstileToken(widget.current)
    const abort = new AbortController()
    const timeout = window.setTimeout(() => abort.abort(), 12000)
    try {
      const response = await fetch("/api/waitlist", {
        method: "POST", headers: { "Content-Type": "application/json" },
        body: JSON.stringify(data), signal: abort.signal,
      })
      const result: unknown = await response.json().catch(() => null)
      if (response.ok && result && typeof result === "object" && "ok" in result && result.ok === true) { setState("saved"); return }
      if (response.status === 400) { setState("invalid"); email.current?.focus() }
      else setState("failed")
    } catch { setState("failed") }
    finally { window.clearTimeout(timeout) }
    // Each bot-check token works once, so get a fresh one for the next try.
    if (widget.current !== null) window.turnstile?.reset(widget.current)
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
            <div ref={check} className="turnstile" />
            <p className="fineprint" id="purpose">We’ll only use your email to contact you about the Repvel beta. <SiteLink href="/privacy#website">Privacy policy</SiteLink></p>
            {state === "invalid" && <p role="alert">Check your email address and try again.</p>}
            {state === "failed" && <p role="alert">We couldn’t confirm your spot. Please try again or <SiteLink href="/support">contact support</SiteLink>.</p>}
          </>
        )}
      </div>
    </section>
  )
}
