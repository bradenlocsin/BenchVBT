"use client"

import { useEffect, useRef, useState, type PointerEvent } from "react"
import { Download, Vibrate, ChartNoAxesColumn, Watch, Plus, MoveHorizontal } from "lucide-react"
import Image from "next/image"
import { Footer } from "./identity"
import { Hero, Navigation } from "./hero"
import { Demo } from "./demo"
import { Waitlist } from "./waitlist"

const questions = [
  ["What do I need to use Repvel?", "The beta requires an Apple Watch running watchOS 26 or later and a paired iPhone running iOS 26 or later. You can record sets on the watch without pulling out your phone."],
  ["How does Repvel estimate speed?", "Repvel uses the motion sensors in your Apple Watch to estimate how fast your wrist moves during the lifting part of each rep. Wrist speed can differ from bar speed. Compare similar sets with the same grip and watch position."],
  ["What does the tap mean?", "A short tap marks a counted rep. A stronger pattern means you reached your chosen speed loss target. The cue can’t predict a failed rep or tell you whether another rep is safe."],
  ["Which lifts can I track?", "Bench press is the main lift. Squat, deadlift, overhead press, lat pulldown, rows, T-bar rows and curls are in testing. Speed loss cues are available on bench press and squat. The others show rep speed."],
  ["Can I fix a missed or assisted rep?", "Yes. Correct a set on either device and mark an attempt as missed, failed, spotted or counted by mistake. Repvel keeps the original speed readings. A rep you add manually has no measured speed."],
  ["Where can I download Repvel?", "Repvel is in development. Join the waitlist for an email when beta spots open. You can try the bench simulation here without signing up."],
] as const

function Comparison() {
  const last = [0.54, 0.57, 0.52, 0.48, 0.43]
  const today = [0.63, 0.65, 0.60, 0.56, 0.58]
  return (
    <figure className="comparison">
      <div className="sub">Sample comparison</div>
      <h3>Bench press <span>185 lb × 5</span></h3>
      <div className="compare-key"><span>Last session</span><span>Today</span></div>
      <div className="compare-plot" role="img" aria-label="Five paired bars. First rep speed rose from 0.54 to 0.63 meters per second. All five reps were faster today.">
        {today.map((speed, i) => (
          <div key={i}>
            <i style={{ height: last[i] / .8 * 100 + "%" }} />
            <i style={{ height: speed / .8 * 100 + "%" }} />
            <small>{i+1}</small>
          </div>
        ))}
      </div>
      <figcaption>First rep <strong>0.54 → <b>0.63 m/s</b></strong></figcaption>
    </figure>
  )
}

function HowItWorks() {
  return (
    <section id="how" className="band how" aria-labelledby="how-title">
      <div className="wrap how-layout reveal">
        <div>
          <p className="eyebrow"><span className="signal"/>How it works</p>
          <h2 id="how-title">From the <em>first rep.</em></h2>
          <div className="steps">
            <div><Watch aria-hidden="true"/><div><h3>Start on your watch</h3><p>Choose bench press, enter the weight and start your set. Repvel estimates rep speed from wrist motion.</p></div></div>
            <div><Vibrate aria-hidden="true"/><div><h3>Feel the slowdown</h3><p>A light tap counts a rep. A stronger tap tells you when you’ve reached your speed loss target.</p></div></div>
            <div><ChartNoAxesColumn aria-hidden="true"/><div><h3>Compare your next set</h3><p>See how your first rep moved the last time you lifted that weight, right on your iPhone.</p></div></div>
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
