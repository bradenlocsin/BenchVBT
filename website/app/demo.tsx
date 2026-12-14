"use client"

import { useEffect, useMemo, useState } from "react"
import { Pause, Play, RotateCcw, Vibrate } from "lucide-react"
import { analyze, sample } from "@/lib/velocity"

export function Demo({ motion }: { motion: boolean }) {
  const [target, setTarget] = useState(20)
  const { reps, cue } = useMemo(() => analyze(sample, target), [target])
  const [end, setEnd] = useState(10)
  const [playing, setPlaying] = useState(false)
  const [inspect, setInspect] = useState<number | null>(null)
  const current = reps[(inspect ?? end) - 1]
  const last = end === reps.length
  const reached = cue !== null && end >= cue
  const goalSpeed = reps[end - 1].best * (1 - target / 100)
  const playLabel = playing ? "Pause" : last ? "Replay set" : "Continue"

  useEffect(() => {
    if (!playing) return
    if (end === reps.length) { setPlaying(false); return }
    const timer = window.setTimeout(() => setEnd(n => Math.min(n + 1, reps.length)), 1000)
    return () => window.clearTimeout(timer)
  }, [playing, end, reps.length])

  function playback() {
    setInspect(null)
    if (playing) { setPlaying(false); return }
    if (last) setEnd(1)
    setPlaying(true)
  }

  return (
    <section id="demo" className="band demo" aria-labelledby="demo-title">
      <div className="wrap demo-layout reveal">
        <div className="demo-text">
          <p className="eyebrow"><span className="signal"/>Live demo</p>
          <h2 id="demo-title">When would <br/><em>you feel it?</em></h2>
          <p className="description">Adjust your target. Replay the set to see when your watch would tap.</p>
          <div className="target">
            <div><label htmlFor="target-slider">Speed loss target</label><output htmlFor="target-slider">{target}%</output></div>
            <input id="target-slider" type="range" min="15" step="1" max="40" value={target} aria-valuetext={target+" percent"}
              style={{backgroundSize: ((target - 15) * 4) + "% 100%"}}
              onChange={e => setTarget(e.currentTarget.valueAsNumber)}/>
            <div className="scale"><span>15%</span><span>40%</span></div>
          </div>
        </div>
        <div className="meter">
          <div className="meter-head">
            <div><div className="sub">Sample set</div><h3>Bench press <span>225 lb</span></h3></div>
            <button className="button quiet replay" type="button" onClick={playback}>
              {playing ? <Pause size={16}/> : last ? <RotateCcw size={16}/> : <Play size={16}/>} {playLabel}
            </button>
          </div>
          <div className="readings" aria-live="off">
            <div><small>Rep</small><strong>{current.number}<span> / 10</span></strong></div>
            <div><small>Speed</small><strong>{current.speed.toFixed(2)}<span> m/s</span></strong></div>
            <div><small>Loss</small><strong>{Math.round(current.drop)}<span>%</span></strong></div>
          </div>
          <div className="chart" role="group" aria-label="Select a rep to inspect its speed and loss" onPointerLeave={() => setInspect(null)}>
            <div className="rule" aria-hidden="true" style={{bottom: goalSpeed / .72 * 100 + "%"}}/>
            {reps.map(rep => {
              const hit = rep.cue && rep.number <= end
              const selected = current.number === rep.number
              return <button type="button" key={rep.index} className={"chart-slot" + (hit ? " cue" : "") + (selected ? " chosen" : "") + (rep.number > end ? " future" : "")}
                aria-pressed={selected}
                aria-label={"Rep " + rep.number + ", " + rep.speed.toFixed(2) + " meters per second, " + Math.round(rep.drop) + "% loss" + (rep.cue ? ", first target cue" : "")}
                onPointerEnter={e => { if (e.pointerType === "mouse" && !playing && rep.number <= end) setInspect(rep.number) }}
                onClick={() => { setInspect(null); setPlaying(false); setEnd(rep.number) }}>
                <span className="bar" style={{height: (rep.speed / .72 * 100) + "%"}}/>
                <span className="number">{rep.number}</span>
              </button>
            })}
          </div>
          <div className="explain">
            <p className={"cue-copy" + (reached ? " triggered" : "")} role="status">
              <Vibrate size={19} className={motion && cue === end ? "ring" : ""} aria-hidden="true"/>
              {reached ? "First target cue on rep " + cue : "Target not reached yet"}
            </p>
            <p>The latest rep and the last two reps’ average must both fall {target}% below your best speed so far.</p>
          </div>
        </div>
      </div>
    </section>
  )
}
