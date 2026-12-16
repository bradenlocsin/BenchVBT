"use client"

import { useEffect, useMemo, useRef, useState, type CSSProperties, type KeyboardEvent, type PointerEvent, type ReactNode } from "react"
import { ArrowRight, ChevronDown, Minus, Pause, Play, Plus, RotateCcw, Shuffle, SlidersHorizontal } from "lucide-react"
import { Barbell } from "@/components/barbell/Barbell"
import type { BarbellEngine } from "@/components/barbell/engine"
import { analyze, loadRange, plates, simulate } from "@/lib/velocity"
import { barHeight, completedAt } from "@/lib/bench"
import { compareTargets, maxTarget, minTarget, outcome, shownPercent, suggestTarget } from "@/lib/summary"

type Status = "preview" | "playing" | "paused" | "done"
type Speed = 1 | 2 | 3
type Rep = ReturnType<typeof analyze>["reps"][number]
const presets = [135, 155, 185, 205, 225, 245, 275, 295, 315, 335, 365, 385, 405]
// The first strong tap holds the set while the three pulses play, 0.45 s
// apart like the watch pattern, so it registers even at 3×.
const cueHold = 1.75
const fill = (value: number, low: number, high: number) => ({ "--fill": (value - low) / Math.max(1, high - low) * 100 + "%" }) as CSSProperties

export function Demo({ motion }: { motion: boolean }) {
  const [max, setMax] = useState(315)
  const [load, setLoad] = useState(225)
  const [seed, setSeed] = useState(1)
  const [target, setTarget] = useState(20)
  const [speed, setSpeed] = useState<Speed>(3)
  const [status, setStatus] = useState<Status>("preview")
  const [done, setDone] = useState(0)
  const [selected, setSelected] = useState<number | null>(null)
  const [adjusted, setAdjusted] = useState<string | null>(null)
  const [settings, setSettings] = useState(false)
  const [near, setNear] = useState(false)
  const [hold, setHold] = useState(true)
  const [stack, setStack] = useState<string | null>(null)
  const [queued, setQueued] = useState(false)
  const [flash, setFlash] = useState(0)
  const [touched, setTouched] = useState(false)    // hides the first-use hint
  const [baseline, setBaseline] = useState<number | null>(null)  // target when the set finished
  const [beckon, setBeckon] = useState(false)

  const set = useMemo(() => simulate(max, load, seed), [max, load, seed])
  const report = useMemo(() => analyze(set.speeds, target), [set, target])
  const result = useMemo(() => outcome(set.speeds, target), [set, target])
  const { reps, cue } = report
  const range = loadRange(max)
  const loaded = stack === plates(load).join()
  // Without motion there is no entrance: plates appear and nothing autoplays.
  const held = hold && motion

  const section = useRef<HTMLElement>(null)
  const grid = useRef<HTMLDivElement>(null)
  const maxInput = useRef<HTMLInputElement>(null)
  const engine = useRef<BarbellEngine | null>(null)
  const clock = useRef(0)
  const doneRef = useRef(0)
  const holding = useRef(0)         // real seconds left in the cue hold
  const cueShown = useRef(false)    // the strong tap has played in this run
  const offscreen = useRef(false)   // paused by scrolling away, not by the visitor
  const auto = useRef<"waiting" | "running" | "off">("waiting")
  const inView = useRef(false)
  const live = useRef({ set, cue, speed, motion, status })
  useEffect(() => { live.current = { set, cue, speed, motion, status } })
  useEffect(() => {
    if (!motion || !inView.current || auto.current !== "waiting") return
    auto.current = "running"
    setHold(false)
    setQueued(true)
  }, [motion])

  // Prepare the renderer as the section approaches, start once it is in view.
  useEffect(() => {
    const el = section.current!
    const approach = new IntersectionObserver(([e]) => {
      if (e.isIntersecting) { setNear(true); approach.disconnect() }
    }, { rootMargin: "900px 0px" })
    let visible = false
    const updatePlayback = () => {
      if (!visible || document.hidden) {
        if (live.current.status === "playing") {
          offscreen.current = true
          setStatus("paused")
        }
      } else if (offscreen.current && live.current.status === "paused") {
        offscreen.current = false
        setStatus("playing")
      }
    }
    // Coverage of the viewport or of the demo, whichever is smaller, so a
    // demo taller than a short phone screen can still count as in view.
    const view = new IntersectionObserver(([e]) => {
      const screen = e.rootBounds?.height ?? window.innerHeight
      const ratio = e.intersectionRect.height / Math.max(1, Math.min(screen, e.boundingClientRect.height))
      if (ratio >= 0.45) {
        visible = true
        // Motion settles after mount; without it the demo waits rather than
        // giving up, so a page restored at this section can still autoplay.
        if (auto.current === "waiting" && live.current.motion) {
          auto.current = "running"
          setHold(false)
          setQueued(true)
        }
      } else if (ratio < 0.12) visible = false
      inView.current = visible
      updatePlayback()
    }, { threshold: Array.from({ length: 21 }, (_, i) => i / 20) })
    approach.observe(el)
    view.observe(grid.current!)
    document.addEventListener("visibilitychange", updatePlayback)
    return () => { approach.disconnect(); view.disconnect(); document.removeEventListener("visibilitychange", updatePlayback) }
  }, [])

  // A queued play starts once the plates on the bar match the weight.
  function settled(stack: number[]) {
    const now = stack.join()
    setStack(now)
    if (queued && now === plates(load).join()) {
      setQueued(false)
      begin(0)
    }
  }

  function begin(from: number) {
    clock.current = from
    const count = completedAt(set, from)
    doneRef.current = count
    cueShown.current = cue !== null && count >= cue
    holding.current = 0
    offscreen.current = false
    setDone(count)
    setSelected(null)
    setBaseline(null)
    setStatus("playing")
  }

  // Playback: one clock drives the bar and the rep count. React renders only
  // when a rep reaches lockout.
  useEffect(() => {
    if (status !== "playing") return
    const bar = engine.current
    if (motion) bar?.setPlayback(true)
    let frame = 0, timer = 0, before = performance.now()
    const complete = (count: number) => {
      const { cue } = live.current
      let strong = false
      for (let n = doneRef.current + 1; n <= count; n++) {
        const now = cue === n && !cueShown.current
        if (now) {
          strong = true
          cueShown.current = true
          holding.current = cueHold
          setFlash(f => f + 1)
        }
        if (live.current.motion) bar?.signal(now ? "cue" : "rep")
      }
      doneRef.current = count
      setDone(count)
      return strong
    }
    const finish = () => {
      setStatus("done")
      bar?.setPlayback(false)
    }
    if (!motion) {
      // Reduced motion steps through whole reps with the bar held at lockout.
      const step = () => {
        const { set, speed } = live.current
        const next = Math.min(set.reps.length, doneRef.current + 1)
        clock.current = set.reps[next - 1]?.top ?? 0
        // The strong tap holds on its rep long enough to read.
        const strong = complete(next)
        if (next >= set.reps.length) finish()
        else timer = window.setTimeout(step, 1100 / speed + (strong ? cueHold * 1000 : 0))
      }
      timer = window.setTimeout(step, 400)
      return () => window.clearTimeout(timer)
    }
    const tick = (now: number) => {
      const dt = Math.min(0.05, (now - before) / 1000)
      before = now
      const { set, speed } = live.current
      if (holding.current > 0) holding.current = Math.max(0, holding.current - dt)
      else clock.current = Math.min(set.duration, clock.current + dt * speed)
      bar?.setLift(barHeight(set, clock.current))
      const count = completedAt(set, clock.current)
      if (count > doneRef.current) complete(count)
      if (clock.current >= set.duration && holding.current <= 0) finish()
      else frame = requestAnimationFrame(tick)
    }
    frame = requestAnimationFrame(tick)
    return () => cancelAnimationFrame(frame)
  }, [status, motion])

  // Any control the visitor touches takes over from the automatic demo.
  function interact() {
    if (auto.current === "waiting") { auto.current = "off"; setHold(false) }
    if (auto.current === "running") auto.current = "off"
    setQueued(false)
    setTouched(true)
  }

  // A new set to show: stop playback, bring the bar to lockout, preview.
  function reset() {
    engine.current?.toRest()
    engine.current?.setPlayback(false)
    clock.current = 0
    doneRef.current = 0
    cueShown.current = false
    offscreen.current = false
    setDone(0)
    setSelected(null)
    setBaseline(null)
    setStatus("preview")
  }

  function changeLoad(value: number) {
    interact()
    const next = Math.min(range.high, Math.max(range.low, Math.round(value / 5) * 5))
    setAdjusted(null)
    if (next === load) return
    setLoad(next)
    reset()
  }
  function changeMax(value: number) {
    interact()
    const limits = loadRange(value)
    const next = Math.min(limits.high, Math.max(limits.low, load))
    setMax(value)
    setAdjusted(next !== load ? `Weight changed to ${next} lb to stay within 60–90% of the max` : null)
    if (next !== load) setLoad(next)
    reset()
  }
  function changeTarget(value: number) {
    interact()
    const next = Math.min(maxTarget, Math.max(minTarget, Math.round(value)))
    if (next === target) return
    const newCue = analyze(set.speeds, next).cue
    cueShown.current = newCue !== null && doneRef.current >= newCue
    holding.current = 0
    // After a finished set, keep the first target to compare against.
    if (status === "done" && baseline === null) setBaseline(target)
    setTarget(next)
    return newCue
  }
  // The takeaway's suggestion: same set, new target, and the tap plays again
  // on whichever rep now earns it.
  function tryTarget(value: number) {
    const newCue = changeTarget(value)
    if (newCue === undefined || newCue === null) return
    setFlash(f => f + 1)
    if (motion) engine.current?.signal("cue")
  }
  // The hero's "Try your bench max" link lands here: point at the max
  // without stopping the demo from playing on its own.
  useEffect(() => {
    let timer = 0
    const point = () => {
      window.clearTimeout(timer)
      timer = window.setTimeout(() => {
        setBeckon(true)
        maxInput.current?.focus({ preventScroll: true })
        timer = window.setTimeout(() => setBeckon(false), 2400)
      }, 450)
    }
    window.addEventListener("repvel:try-max", point)
    return () => { window.clearTimeout(timer); window.removeEventListener("repvel:try-max", point) }
  }, [])
  function another() {
    interact()
    setSeed(seed + 1)
    reset()
  }

  function playback() {
    interact()
    if (status === "playing") { setStatus("paused"); return }
    if (!loaded) { setQueued(true); return }
    if (status === "paused") {
      // After inspecting a rep, continue from the last completed lockout.
      if (selected !== null && doneRef.current) clock.current = set.reps[doneRef.current - 1].top
      setSelected(null)
      offscreen.current = false
      setStatus("playing")
      return
    }
    reset()
    begin(0)
  }

  // Choosing a rep pauses on it. Later reps scrub forward to that lockout;
  // earlier ones are inspected without discarding the rest of the set.
  function pick(number: number) {
    interact()
    if (!loaded && status === "preview") return
    if (selected === number) { setSelected(null); return }
    const rep = set.reps[number - 1]
    // A finished set stays finished: inspecting it offers a replay, not a resume.
    if (status === "done") { setSelected(number); return }
    if (number > doneRef.current) {
      clock.current = rep.top
      doneRef.current = number
      cueShown.current = cue !== null && number >= cue
      setDone(number)
    }
    engine.current?.setLift(1)
    setSelected(number)
    setStatus("paused")
  }

  const label = status === "playing" ? "Pause" : status === "paused" ? "Resume" : status === "done" ? "Replay set" : "Play set"
  const icon = status === "playing" ? <Pause size={18} fill="currentColor"/> : status === "done" ? <RotateCcw size={18}/> : <Play size={18} fill="currentColor"/>
  const shown = selected ?? done
  const current = shown ? reps[shown - 1] : null
  const reached = cue !== null && done >= cue
  const cueRep = cue ? reps[cue - 1] : null
  const cueLoss = cueRep ? shownPercent(cueRep.drop, target) : 0
  // The strong tap is happening, as opposed to being previewed.
  const tapping = reached && status !== "preview"
  const share = Math.round(load / max * 100)
  const choices = presets.filter(p => p >= range.low && p <= range.high)
  const suggestion = status === "done" && (baseline === null || baseline === target) ? suggestTarget(set.speeds, target) : null
  const comparison = status === "done" && baseline !== null && baseline !== target ? compareTargets(set.speeds, baseline, target) : null

  let headline: string, detail: string, footer: ReactNode = null
  if (status === "done") {
    headline = result.title
    detail = result.detail
    if (comparison) footer = (
      <div className="targets">
        <dl>{comparison.rows.map(row => (
          <div key={row.target} className={row.target === target ? "now" : ""}>
            <dt>{row.target}% target</dt><dd>{row.cue === null ? "No tap" : `Rep ${row.cue}`}</dd>
          </div>
        ))}</dl>
        <p>{comparison.note}</p>
      </div>
    )
    else if (suggestion !== null) footer = (
      <button type="button" className="suggest" onClick={() => tryTarget(suggestion)}>
        Try a {suggestion}% target<ArrowRight size={15} aria-hidden="true"/>
      </button>
    )
  } else if (status === "preview") {
    headline = cue ? `Strong tap on rep ${cue}` : `No strong tap at ${target}%`
    detail = cue ? `Preview · ${cueLoss}% speed loss at a ${target}% target`
      : result.kind === "unmet" ? (result.crossed.length === 1
        ? `Rep ${result.crossed[0]} drops ${shownPercent(reps[result.crossed[0] - 1].drop, target)}%, but the two-rep average stays under ${target}%`
        : `${result.crossed.length} reps drop past ${target}%, but the two-rep average stays under it`)
      : `Speed loss peaks at ${shownPercent(report.peak, target)}% · ${target}% target`
  } else if (reached) {
    headline = `Strong tap on rep ${cue}`
    detail = `${cueLoss}% slower than your fastest rep. Your Apple Watch would play three strong taps here.`
  } else {
    headline = "Light tap on every rep"
    detail = `Strong tap once your reps slow ${target}% from your fastest`
  }

  return (
    <section ref={section} id="demo" className="band demo" aria-labelledby="demo-title">
      <div ref={grid} className="wrap demo-grid reveal">
        <div className="demo-side">
          <div className="demo-intro">
            <p className="eyebrow"><span className="signal"/>Live demo</p>
            <h2 id="demo-title">Load the bar. <em>See when you slow down.</em></h2>
            <p className="description">As you fatigue, your reps slow down. Choose a weight and see when Repvel would tap your wrist.</p>
          </div>

          <div className="weight" role="group" aria-labelledby="weight-label">
            <div className="weight-head">
              <span id="weight-label">Weight on bar</span>
              <span className="share">{share}% of max</span>
            </div>
            <div className="weight-row">
              <button type="button" className="step" aria-label="5 pounds lighter" disabled={load <= range.low} onClick={() => changeLoad(load - 5)}><Minus size={18}/></button>
              <output htmlFor="weight-slider" aria-live="polite"><b>{load}</b><span> lb</span></output>
              <button type="button" className="step" aria-label="5 pounds heavier" disabled={load >= range.high} onClick={() => changeLoad(load + 5)}><Plus size={18}/></button>
            </div>
            <input id="weight-slider" className="range" type="range" min={range.low} max={range.high} step={5} value={load}
              aria-label="Weight on bar" aria-valuetext={`${load} pounds, ${share}% of max`} style={fill(load, range.low, range.high)}
              onChange={e => changeLoad(e.currentTarget.valueAsNumber)}/>
            {adjusted ? <p className="note" role="status">{adjusted}</p> : choices.length > 1 && (
              <div className="presets" aria-label="Quick loads">
                {choices.map(p => <button type="button" key={p} aria-pressed={p === load} onClick={() => changeLoad(p)}>{p}</button>)}
              </div>
            )}
          </div>

          <button type="button" className="settings-toggle" aria-expanded={settings} aria-controls="demo-settings" onClick={() => setSettings(!settings)}>
            <SlidersHorizontal size={16} aria-hidden="true"/>
            <span>Speed loss target</span>
            <span className="values">{target}%</span>
            <ChevronDown size={16} aria-hidden="true"/>
          </button>
          <div id="demo-settings" className={"settings" + (settings ? " open" : "")}>
            <label className={"control max" + (beckon ? " beckon" : "")}>
              <span><span>Your bench press max</span><output>{max} lb</output></span>
              <input ref={maxInput} aria-label="Bench press max" className="range" type="range" min={135} max={405} step={5} value={max} aria-valuetext={max + " pounds"}
                style={fill(max, 135, 405)} onChange={e => changeMax(e.currentTarget.valueAsNumber)}/>
            </label>
            <label className="control">
              <span><span>Speed loss target</span><output>{target}%</output></span>
              <input aria-label="Speed loss target" className="range" type="range" min={minTarget} max={maxTarget} step={1} value={target} aria-valuetext={target + " percent"}
                style={fill(target, minTarget, maxTarget)} onChange={e => changeTarget(e.currentTarget.valueAsNumber)}/>
            </label>
          </div>

          <div className="play">
            <button type="button" className="button primary play-main" onClick={playback} aria-describedby="demo-status">
              {queued ? <><span className="spinner" aria-hidden="true"/>Loading plates</> : <>{icon}{label}</>}
            </button>
            <div className="speeds" role="radiogroup" aria-label="Playback speed" title="Playback speed">
              {([1, 2, 3] as const).map(s => (
                <button type="button" key={s} role="radio" aria-checked={speed === s} aria-label={`${s} times speed`} onClick={() => { interact(); setSpeed(s) }}>{s}×</button>
              ))}
            </div>
          </div>
          <div className="aside">
            <button type="button" className="another" onClick={another} title="Same lifter, a different day: rep speeds vary a little"><Shuffle size={14} aria-hidden="true"/>Try a different day</button>
            <p className="caveat">The simulator uses an illustrative lifter. It can’t predict your performance or your safe lifting limits.</p>
          </div>
        </div>

        <div className="demo-stage">
          <div className="stage">
            {flash > 0 && reached && motion && <span className="glow" key={"g" + flash} aria-hidden="true"/>}
            {near ? (
              <Barbell weight={load} hold={held} intro={motion} reducedMotion={!motion}
                onEngine={e => {
                  engine.current = e
                  if (e) setStack(e.stack.join())
                  if (e && process.env.NODE_ENV !== "production") (window as unknown as { __barbell?: BarbellEngine }).__barbell = e
                }}
                onSettled={settled}
                label={`Barbell loaded to ${load} pounds`}/>
            ) : <div className="barbell"/>}
          </div>

          <dl className={"readouts" + (selected !== null ? " inspecting" : "")}>
            <div><dt>{selected !== null ? `Rep ${selected} selected` : "Rep"}</dt>
              <dd><b key={"r" + shown}>{shown || "–"}</b><span> / {reps.length}</span></dd></div>
            <div><dt>Speed</dt><dd><b key={"s" + shown}>{current ? current.speed.toFixed(2) : "–"}</b><span> m/s</span></dd></div>
            <div className={current?.cue ? "hit" : ""}><dt>{current?.cue ? "Speed loss · tap" : "Loss"}</dt>
              <dd><b key={"l" + shown + "-" + target + (current?.cue ? "-" + flash : "")}>{current ? shownPercent(current.drop, target) : "–"}</b><span>%</span></dd></div>
          </dl>

          <Chart set={set} reps={reps} done={done} selected={selected} status={status} target={target} flash={flash} hint={!touched}
            onPick={pick} onTarget={changeTarget}/>

          <div id="demo-status" className={"status" + (reached || (status === "preview" && cue) ? " reached" : "") + (status === "preview" ? " preview" : "") + (status === "done" ? " summary" : "")} role="status">
            <Haptic key={"h" + (tapping ? flash : 0)} />
            <div className="status-copy">
              <strong>{headline}</strong>
              <span>{detail}</span>
              {footer}
            </div>
          </div>

          <details className="demo-how">
            <summary>How the tap works</summary>
            <p>Every counted rep gets a light tap. Repvel compares each rep with the fastest rep so far. The strong tap comes when this rep and the average of the last two are both at least {target}% slower, so one slow reading can’t set it off. On the watch, it plays as three strong pulses. This page only shows it.</p>
          </details>
        </div>
      </div>

      <div className="wrap demo-next reveal">
        <div>
          <h3>Now imagine seeing <em>your own reps.</em></h3>
          <p>Get real-time feedback from your Apple Watch during your next bench session.</p>
        </div>
        <a className="button primary" href="#waitlist">Join the waitlist<ArrowRight size={18} aria-hidden="true"/></a>
      </div>
    </section>
  )
}

// A small line drawing of the watch. When the strong tap plays it shakes
// three times, 0.45 s apart, with haptic arcs on both sides.
function Haptic() {
  return (
    <svg className="haptic" viewBox="0 0 48 48" aria-hidden="true">
      <g className="waves" fill="none" strokeWidth="1.5" strokeLinecap="round">
        <path className="near" d="M10 17.5c-2 4-2 9 0 13"/><path className="far" d="M5.5 14.5c-3.4 6-3.4 13 0 19"/>
        <path className="near" d="M38 17.5c2 4 2 9 0 13"/><path className="far" d="M42.5 14.5c3.4 6 3.4 13 0 19"/>
      </g>
      <g className="watch">
        <path className="band" d="M18.5 6.5h11l1 6h-13zM17.5 35.5h13l-1 6h-11z"/>
        <rect className="case" x="14.5" y="11.5" width="19" height="25" rx="6"/>
        <rect className="screen" x="17" y="14" width="14" height="20" rx="4"/>
        <rect className="crown" x="33.5" y="18" width="2" height="5" rx="1"/>
      </g>
    </svg>
  )
}

function Chart({ set, reps, done, selected, status, target, flash, hint, onPick, onTarget }: {
  set: ReturnType<typeof simulate>; reps: Rep[]; done: number; selected: number | null
  status: Status; target: number; flash: number; hint: boolean; onPick: (n: number) => void; onTarget: (t: number) => void
}) {
  const plot = useRef<HTMLDivElement>(null)
  const [hover, setHover] = useState<number | null>(null)
  const [dragging, setDragging] = useState(false)
  const grab = useRef(0)  // pointer offset from the line, so grabbing never jumps
  // The scale is fixed for the whole set, so bars never rescale while playing.
  const top = Math.ceil(Math.max(0.3, ...set.speeds) * 1.12 * 20) / 20
  const columns = Math.max(8, reps.length)
  const shown = selected ?? done
  // The line sits at the target below the fastest rep established so far.
  const best = status === "preview" ? (reps.at(-1)?.best ?? 0) : shown ? reps[shown - 1].best : (reps[0]?.speed ?? 0)
  const line = best * (1 - target / 100)
  const y = (speed: number) => (1 - speed / top) * 100

  function drag(e: PointerEvent<HTMLDivElement>) {
    const box = plot.current!.getBoundingClientRect()
    const speed = (1 - (e.clientY - grab.current - box.top) / box.height) * top
    if (best > 0) onTarget((1 - speed / best) * 100)
  }
  function key(e: KeyboardEvent<HTMLDivElement>) {
    const step = e.shiftKey ? 5 : 1
    const moves: Record<string, number> = { ArrowUp: -step, ArrowRight: -step, ArrowDown: step, ArrowLeft: step, PageUp: -5, PageDown: 5 }
    if (e.key in moves) { e.preventDefault(); onTarget(target + moves[e.key]) }
    if (e.key === "Home") { e.preventDefault(); onTarget(minTarget) }
    if (e.key === "End") { e.preventDefault(); onTarget(maxTarget) }
  }
  const tipRep = hover ? reps[hover - 1] : null
  return (
    <div className={"velocity" + (status === "preview" ? " previewing" : "")}>
      <div className="plot" ref={plot}>
        <div className="bars" role="group" aria-label="Rep speeds. Select a rep to inspect it." onPointerLeave={() => setHover(null)}>
          {Array.from({ length: columns }, (_, i) => {
            const rep = reps[i]
            if (!rep) return <span key={i} className="slot empty" aria-hidden="true"/>
            const complete = rep.number <= done
            const classes = ["slot", complete ? "complete" : "pending", rep.cue ? "cue" : "", selected === rep.number ? "selected" : ""].join(" ")
            const height = 100 - y(rep.speed)
            return (
              <button type="button" key={i} className={classes}
                aria-pressed={selected === rep.number}
                aria-label={`Rep ${rep.number}, ${rep.speed.toFixed(2)} meters per second, ${shownPercent(rep.drop, target)}% speed loss${rep.cue ? ", first strong tap" : ""}${complete ? "" : ", not played yet"}`}
                onPointerEnter={e => { if (e.pointerType === "mouse") setHover(rep.number) }}
                onFocus={e => { if (e.currentTarget.matches(":focus-visible")) setHover(rep.number) }} onBlur={() => setHover(null)}
                onClick={() => onPick(rep.number)}>
                <span className="track" style={{ height: height + "%" }}><span className="fill"/></span>
                {rep.cue && <span className={"tap" + (complete && flash > 0 ? " beat" : "")} key={"t" + flash} style={{ bottom: height + "%" }} aria-hidden="true"><i/></span>}
                {(columns <= 14 || rep.number % 2 === 1 || rep.cue) && <span className="num">{rep.number}</span>}
              </button>
            )
          })}
        </div>
        {line > 0 && (
          <div className={"threshold" + (dragging ? " dragging" : "")} style={{ top: y(line) + "%" }}>
            <span className="rule" aria-hidden="true"/>
            <div className="handle" role="slider" tabIndex={0} aria-orientation="vertical"
              aria-label="Speed loss target. Move the line up for a smaller loss or down for a larger one."
              aria-valuemin={minTarget} aria-valuemax={maxTarget} aria-valuenow={target} aria-valuetext={target + "% speed loss"}
              onPointerDown={e => {
                e.preventDefault()
                e.currentTarget.setPointerCapture(e.pointerId)
                const box = plot.current!.getBoundingClientRect()
                grab.current = e.clientY - (box.top + y(line) / 100 * box.height)
                setDragging(true)
              }}
              onPointerMove={e => { if (dragging) drag(e) }}
              onPointerUp={e => { e.currentTarget.releasePointerCapture(e.pointerId); setDragging(false) }}
              onPointerCancel={() => setDragging(false)}
              onKeyDown={key}>
              <span className="knob" aria-hidden="true"/>
              <span className="tag">{target}% loss</span>
              <span className={"drag" + (hint && !dragging ? "" : " gone")} aria-hidden="true">Drag</span>
            </div>
          </div>
        )}
        {tipRep && (
          <div className={"tip" + (tipRep.index / columns > 0.6 ? " left" : "")} style={{ left: (tipRep.index + 0.5) / columns * 100 + "%", top: y(tipRep.speed) + "%" }} aria-hidden="true">
            <strong>Rep {tipRep.number} · {tipRep.speed.toFixed(2)} m/s</strong>
            <span>{shownPercent(tipRep.drop, target)}% below fastest{tipRep.cue ? " · first strong tap" : ""}</span>
          </div>
        )}
      </div>
      <p className="axis" aria-hidden="true"><span>Rep speed, m/s</span><span>{status === "preview" ? "Preview" : `${done} of ${reps.length} reps`}</span></p>
    </div>
  )
}
