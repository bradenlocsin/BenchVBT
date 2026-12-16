"use client"

import { useEffect, useRef, useState, type CSSProperties, type PointerEvent } from "react"
import { Activity, Download, Vibrate, ChartNoAxesColumn, Plus, MoveHorizontal } from "lucide-react"
import Image from "next/image"
import { Footer } from "./identity"
import { Hero, Navigation } from "./hero"
import { Demo } from "./demo"
import { Waitlist } from "./waitlist"
import { structuredData } from "./structured-data"

const questions = [
  ["What do I need to use Repvel?", "The beta requires an Apple Watch running watchOS 26 or later and a paired iPhone running iOS 26 or later. You can record sets on the watch without pulling out your phone."],
  ["How does Repvel estimate speed?", "Repvel uses the motion sensors in your Apple Watch to estimate how fast your wrist moves during the lifting part of each rep. Wrist speed can differ from bar speed. Compare similar sets with the same grip and watch position."],
  ["What does the tap mean?", "A short tap marks a counted rep. A stronger pattern means you reached your chosen speed loss target. The cue can’t predict a failed rep or tell you whether another rep is safe."],
  ["Which lifts can I track?", "Bench press is the main lift. Squat, deadlift, overhead press, lat pulldown, rows, T-bar rows and curls are in testing. Speed loss cues are available on bench press and squat. The others show rep speed."],
  ["Can I fix a missed or assisted rep?", "Yes. Correct a set on either device and mark an attempt as missed, failed, spotted or counted by mistake. Repvel keeps the original speed readings. A rep you add manually has no measured speed."],
  ["Where can I download Repvel?", "Repvel is in development. Join the waitlist for an email when beta spots open. You can try the bench simulation here without signing up."],
] as const

// Illustrative numbers only. The headline percentage is computed from them.
const lastWeek = [0.50, 0.48, 0.45, 0.42, 0.38]
const thisWeek = [0.60, 0.58, 0.55, 0.51, 0.46]
const gain = Math.round((thisWeek[0] / lastWeek[0] - 1) * 100)
const scale = 0.7

function Comparison() {
  const week = (name: string, speeds: number[], now = false) => (
    <div className={now ? "now" : undefined}>
      <dt>{name}</dt>
      <dd><span>225 lb × {speeds.length}</span><strong>{speeds[0].toFixed(2)}<i> m/s</i></strong><small>first rep</small></dd>
    </div>
  )
  return (
    <figure className="comparison">
      <div className="compare-head"><span className="sub">Bench press</span><span className="sub">Illustrative</span></div>
      <dl className="weeks">
        {week("Last week", lastWeek)}
        {week("This week", thisWeek, true)}
      </dl>
      <div className="compare-plot" role="img" aria-label={`Five reps each week. The first rep rose from ${lastWeek[0].toFixed(2)} to ${thisWeek[0].toFixed(2)} meters per second, ${gain}% faster. Every rep was faster this week.`}>
        {thisWeek.map((speed, i) => (
          <div key={i} className={i ? undefined : "first"} style={{ "--i": i } as CSSProperties}>
            <i style={{ height: lastWeek[i] / scale * 100 + "%" }} />
            <i style={{ height: speed / scale * 100 + "%" }} />
            <small>{i + 1}</small>
          </div>
        ))}
      </div>
      <figcaption>
        <span className="compare-key"><span>Last week</span><span>This week</span></span>
        <strong><b>+{gain}%</b> faster</strong>
      </figcaption>
    </figure>
  )
}

function HowItWorks() {
  return (
    <section id="how" className="band how" aria-labelledby="how-title">
      <div className="wrap how-layout reveal">
        <div>
          <p className="eyebrow"><span className="signal"/>Why rep speed</p>
          <h2 id="how-title">Same weight. Same reps. <em>Different story.</em></h2>
          <p className="description">You benched 225 for five reps last week. You did it again today. Your workout log looks identical. Today, your first rep was {gain}% faster.</p>
          <p className="description aside-copy">When sleep, warm-up and technique are similar, a faster bar at the same weight can be an early sign you’re getting stronger.</p>
          <div className="steps">
            <div><ChartNoAxesColumn aria-hidden="true"/><div><h3>See progress between personal records</h3><p>Compare your first rep with the last time you lifted that weight, right on your iPhone.</p></div></div>
            <div><Activity aria-hidden="true"/><div><h3>Recognize fatigue as your reps slow down</h3><p>Repvel estimates each rep’s speed from your Apple Watch’s motion sensors, so you can watch a set wind down.</p></div></div>
            <div><Vibrate aria-hidden="true"/><div><h3>Feel a tap at your speed loss target</h3><p>A light tap counts each rep. A stronger tap means you’ve slowed by the amount you chose.</p></div></div>
          </div>
        </div>
        <Comparison />
      </div>
    </section>
  )
}

function Reports({ motion }: { motion: boolean }) {
  const frame = useRef<HTMLDivElement>(null)
  function move(e: PointerEvent<HTMLDivElement>) {
    if (!motion || (e.pointerType !== "mouse" && !e.isPrimary)) return
    const rect = e.currentTarget.getBoundingClientRect()
    const x = Math.min(1, Math.max(0, (e.clientX - rect.left) / rect.width))
    const y = Math.min(1, Math.max(0, (e.clientY - rect.top) / rect.height))
    const style = e.currentTarget.style
    style.setProperty("--pitch", (0.5 - y) * 25 + "deg")
    style.setProperty("--yaw", (x - 0.5) * 32 + "deg")
    style.setProperty("--shine", x * 100 + "%")
    e.currentTarget.classList.add("tracking")
  }
  function center() {
    const card = frame.current
    if (!card) return
    card.classList.remove("tracking")
    for (const name of ["--pitch", "--yaw", "--shine"]) card.style.removeProperty(name)
  }
  useEffect(() => { if (!motion) center() }, [motion])
  return (
    <section id="reports" className="reports band" aria-labelledby="reports-title">
      <div className="wrap reports-layout reveal">
        <div className="report-text">
          <p className="eyebrow"><span className="signal"/>Share cards</p>
          <h2 id="reports-title">Your set, <br/><em>rep by rep.</em></h2>
          <p className="description">Share the full set in one image. Your fastest rep, speed loss and personal bests fit inside a Story with room for a caption.</p>
          <a className="button quiet" href="/assets/Repvel-Story.png" download="Repvel-Story.png"><Download size={18} aria-hidden="true"/>Save sample card</a>
        </div>
        <figure className="example">
          <div className="tilt" ref={frame} onPointerMove={move} onPointerDown={move} onPointerCancel={center} onPointerLeave={center} onPointerUp={center}>
            <div className="card">
              <Image unoptimized loading="lazy" decoding="async" draggable={false} alt="Sample bench press report. 225 pounds for 10 reps, best speed 0.65 meters per second and final speed loss 75 percent." src="/assets/Repvel-Story.png" width="1080" height="1920"/>
            </div>
          </div>
          {motion && <figcaption><MoveHorizontal size={16} aria-hidden="true"/>Drag to tilt</figcaption>}
        </figure>
      </div>
    </section>
  )
}

function FAQ() {
  return (
    <section className="band faq" id="faq" aria-labelledby="faq-title">
      <div className="wrap faq-layout reveal">
        <div>
          <p className="eyebrow"><span className="signal"/>FAQ</p>
          <h2 id="faq-title">Before <em>you lift.</em></h2>
        </div>
        <div>
          {questions.map(([q,a]) => <details key={q}>
            <summary>{q}<Plus size={21} aria-hidden="true"/></summary>
            <p>{a}</p>
          </details>)}
        </div>
      </div>
    </section>
  )
}

export default function Home() {
  const [motion, setMotion] = useState(false)
  useEffect(() => {
    const media = window.matchMedia("(prefers-reduced-motion: reduce)")
    const update = () => {
      let enable = !media.matches
      try { enable = enable && localStorage.getItem("repvel-motion") !== "off" } catch {}
      setMotion(enable)
    }
    update()
    media.addEventListener("change", update)
    return () => media.removeEventListener("change", update)
  }, [])
  useEffect(() => {
    if (!motion) return
    const observer = new IntersectionObserver(entries => {
      for (const entry of entries) if (entry.isIntersecting) {
        entry.target.classList.remove("waiting")
        observer.unobserve(entry.target)
      }
    }, {rootMargin: "0px 0px 40px 0px"})
    const blocks = document.querySelectorAll(".reveal")
    blocks.forEach(el => {
      if (el.getBoundingClientRect().top > innerHeight + 40) { el.classList.add("waiting"); observer.observe(el) }
    })
    return () => {
      observer.disconnect()
      blocks.forEach(el => el.classList.remove("waiting"))
    }
  }, [motion])
  function toggle() {
    setMotion(!motion)
    try { localStorage.setItem("repvel-motion", motion ? "off" : "on") } catch {}
  }
  return (
    <div id="top" className={motion ? "site moving" : "site still"}>
      <script type="application/ld+json" dangerouslySetInnerHTML={{ __html: structuredData }} />
      <a className="skip" href="#main">Skip navigation</a>
      <Navigation />
      <main id="main">
        <Hero motion={motion} onMotion={toggle}/>
        <HowItWorks />
        <Demo motion={motion}/>
        <Reports motion={motion}/>
        <FAQ/>
        <Waitlist motion={motion}/>
      </main>
      <Footer />
    </div>
  )
}
