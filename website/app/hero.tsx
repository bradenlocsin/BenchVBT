"use client"

import { useEffect, useRef, useState } from "react"
import Image from "next/image"
import { Activity, Menu, X, Pause, Play, Watch, Smartphone } from "lucide-react"
import { sample, analyze } from "@/lib/velocity"
import { Brand } from "./identity"
import { Current } from "./current"

const workout = analyze(sample, 20)
const sections = [
  ["overview", "Overview"], ["how", "Why speed"], ["demo", "Live demo"], ["reports", "Share cards"], ["faq", "FAQ"]
] as const

export function Navigation() {
  const [expanded, setExpanded] = useState(false)
  const [active, setActive] = useState("overview")
  const toggle = useRef<HTMLButtonElement>(null)
  useEffect(() => {
    const list = [...sections.map(s => s[0]), "waitlist"].map(id => document.getElementById(id)!)
    const mark = () => {
      // By position, not document order: phones show the demo before "Why speed".
      const current = list.filter(s => s && s.getBoundingClientRect().top <= window.innerHeight * .36)
        .sort((a, b) => a.getBoundingClientRect().top - b.getBoundingClientRect().top)
      setActive(current.at(-1)?.id ?? "overview")
    }
    const close = (e: KeyboardEvent) => {
      if (e.key === "Escape" && expanded) { setExpanded(false); toggle.current?.focus() }
    }
    mark()
    window.addEventListener("scroll", mark, { passive: true })
    window.addEventListener("keydown", close)
    return () => { window.removeEventListener("scroll", mark); window.removeEventListener("keydown", close) }
  }, [expanded])
  return (
    <header className="masthead" onClick={e => {
      if ((e.target as HTMLElement).closest("a")) setExpanded(false)
    }} onBlur={e => {
      if (!e.currentTarget.contains(e.relatedTarget as Node)) setExpanded(false)
    }}>
      <div className="wrap head-inner">
        <Brand />
        <button ref={toggle} className="menu" aria-expanded={expanded} aria-controls="sections" aria-label={expanded ? "Close menu" : "Open menu"}
          onClick={() => setExpanded(old => !old)}>{expanded ? <X /> : <Menu />}</button>
        <nav id="sections" aria-label="Main navigation" className={expanded ? "shown" : ""}>
          {sections.map(([id, text]) => <a key={id} href={"#" + id} aria-current={active === id ? "location" : undefined}>{text}</a>)}
        </nav>
        <a className="button head-cta" href="#waitlist">Join waitlist</a>
      </div>
    </header>
  )
}

function WatchModel({ repIndex, motion }: { repIndex: number; motion: boolean }) {
  const rep = workout.reps[repIndex]
  return (
    <div className="watch-scene" role="img" aria-label="Animated sample of a 225 pound bench press set on Apple Watch">
      <div className="watch-mount">
        <div className="watch-body">
          <Image unoptimized width={1254} height={1254} fetchPriority="high" src="/assets/watch.webp" alt="" draggable={false} />
          <svg className="watch-ui" viewBox="0 0 1254 1254" aria-hidden="true" fill="#fff">
            <g transform="matrix(.974 .067 -.12 1 246 199)">
              <g transform="translate(167 68) scale(.53)">
                <g transform="matrix(1 0 -.18 1 16.2 0)" fill="#2ee0ad">
                  <rect x="1" y="44" width="25" height="46" rx="12.5"/>
                  <rect x="34" y="22" width="25" height="68" rx="12.5"/>
                  <rect x="67" width="25" height="90" rx="12.5" fill="#57c4ff"/>
                </g>
              </g>
              <text x="239" y="113" fontSize="59" fontWeight="650" letterSpacing="-2.2">Repvel</text>
              <g textAnchor="middle">
                <text x="297" y="206" fill="#60ebbd" fontSize="41" fontWeight="600" letterSpacing="4">BENCH PRESS</text>
                <text x="297" y="380" fontSize="164" fontWeight="610" letterSpacing="-8">
                  {rep.speed.toFixed(2)}<tspan fontSize="57" letterSpacing="-2" fill="#a4afb7" dx="19">m/s</tspan>
                </text>
                <g transform="translate(54 420)">
                  {workout.reps.map(({ speed, index }) => {
                    const height = index <= repIndex ? 134 * speed / .65 : 11
                    return <rect key={index} x={index * 49} y={143 - height} width="36" height={height} rx="9"
                      className="watch-bar" fill={index > repIndex ? "#243039" : "hsl(" + (158 + index * 5) + " 82% 60%)"}/>
                  })}
                </g>
                <text x="297" y="659" fontSize="54" fontWeight="550" letterSpacing="-1.65">
                  225 lb<tspan dx="18" dy="-3" fill="#82939f">·</tspan><tspan dx="18" dy="3">{rep.number} {rep.number === 1 ? "rep" : "reps"}</tspan>
                </text>
              </g>
            </g>
          </svg>
        </div>
      </div>
      <div className="leader peak">
        <svg viewBox="0 0 92 50" aria-hidden="true"><path d="M2 47 47 2H92"/><circle cx="2" cy="47" r="4"/></svg>
        <small>Best speed</small><b>{rep.best.toFixed(2)} <i>m/s</i></b>
      </div>
      <div className="leader drop">
        <svg viewBox="0 0 92 50" aria-hidden="true"><path d="M0 48H46L90 3"/><circle key={motion ? repIndex : -1} cx="90" cy="3" r="4"/></svg>
        <small>Speed loss</small><b>{Math.round(rep.drop)}<i>%</i></b>
      </div>
    </div>
  )
}

export function Hero({ motion, onMotion }: { motion: boolean; onMotion: () => void }) {
  const [rep, setRep] = useState(5)
  const section = useRef<HTMLElement>(null)
  useEffect(() => {
    if (!motion) return
    let timer = 0
    let visible = false
    const schedule = () => {
      window.clearInterval(timer)
      if (visible && !document.hidden) timer = window.setInterval(() => setRep(r => (r + 1) % sample.length), 2260)
    }
    const observer = new IntersectionObserver(([entry]) => { visible = entry.isIntersecting; schedule() })
    observer.observe(section.current!)
    document.addEventListener("visibilitychange", schedule)
    return () => {
      window.clearInterval(timer)
      observer.disconnect()
      document.removeEventListener("visibilitychange", schedule)
    }
  }, [motion])
  return (
    <section ref={section} id="overview" aria-labelledby="headline" className="hero">
      <Current motion={motion} />
      <div className="wrap hero-frame">
        <div className="hero-copy">
          <div className="eyebrow hero-label"><span className="signal"/><span>Velocity-based training</span></div>
          <h1 id="headline">Know your<br/><em>rep speed.</em></h1>
          <p>See the progress your workout log misses. Repvel estimates every rep’s speed on Apple Watch and taps your wrist when your bench press slows to your target.</p>
          <div className="actions">
            <a href="#waitlist" className="button primary">Join waitlist</a>
            <a href="#demo" className="button quiet" onClick={() => window.dispatchEvent(new Event("repvel:try-max"))}>
              <Activity size={19} aria-hidden="true"/>Try your bench max
            </a>
          </div>
        </div>
        <WatchModel repIndex={rep} motion={motion}/>
        <div className="hero-foot">
          <div className="compat"><span><Watch size={17} aria-hidden="true"/>Apple Watch</span><span><Smartphone size={16} aria-hidden="true"/>iPhone</span></div>
          <button className="motion" type="button" onClick={onMotion} aria-label={motion ? "Pause motion" : "Play motion"} title={motion ? "Pause motion" : "Play motion"}>
            {motion ? <Pause size={13} fill="currentColor" aria-hidden="true"/> : <Play size={13} fill="currentColor" aria-hidden="true"/>}
            <span>Sample set</span>
            <span className="ticks" aria-hidden="true">{sample.map((_,i) => <i key={i} className={rep === i ? "now" : rep > i ? "past" : ""}/>)}</span>
          </button>
        </div>
      </div>
    </section>
  )
}
