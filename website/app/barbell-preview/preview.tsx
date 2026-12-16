"use client"

import { useRef, useState } from "react"
import { Minus, Plus, RotateCcw } from "lucide-react"
import { Barbell } from "@/components/barbell/Barbell"
import type { BarbellEngine, View } from "@/components/barbell/engine"
import { maxWeight, minWeight, platesFor } from "@/components/barbell/plates"
import "./preview.css"

const presets = [45, 95, 135, 185, 225, 245, 275, 315, 405]

function viewFromQuery(): Partial<View> {
  if (typeof window === "undefined") return {}
  const q = new URLSearchParams(window.location.search)
  const view: Partial<View> = {}
  for (const key of ["azimuth", "elevation", "fov"] as const) if (q.has(key)) view[key] = Number(q.get(key))
  return view
}

export function Preview() {
  const [weight, setWeight] = useState(225)
  const [slow, setSlow] = useState(false)
  const [large, setLarge] = useState(true)
  const [reduced, setReduced] = useState(false)
  const [run, setRun] = useState(0)
  const [view] = useState(viewFromQuery)
  const engine = useRef<BarbellEngine | null>(null)

  const change = (value: number) => setWeight(Math.min(maxWeight, Math.max(minWeight, value)))
  const stack = platesFor(weight)
  return (
    <main className="bp">
      <div className={"bp-stage" + (large ? " large" : "")}>
        <Barbell key={run} intro weight={weight} reducedMotion={reduced} timeScale={slow ? 0.22 : 1} view={view}
          onEngine={e => { engine.current = e; (window as unknown as { barbell?: BarbellEngine | null }).barbell = e }}/>
      </div>
      <div className="bp-panel">
        <div className="bp-readout">
          <strong>{weight}<span> lb</span></strong>
          <p>{stack.length ? stack.join(" + ") : "Empty bar"} <span>per side</span></p>
        </div>
        <div className="bp-row">
          <button type="button" aria-label="5 pounds lighter" onClick={() => change(weight - 5)}><Minus size={16}/></button>
          <input type="range" min={minWeight} max={maxWeight} step={5} value={weight} aria-label="Total weight"
            aria-valuetext={weight + " pounds"} onChange={e => change(e.currentTarget.valueAsNumber)}/>
          <button type="button" aria-label="5 pounds heavier" onClick={() => change(weight + 5)}><Plus size={16}/></button>
        </div>
        <div className="bp-presets">
          {presets.map(p => <button type="button" key={p} aria-pressed={p === weight} onClick={() => change(p)}>{p}</button>)}
        </div>
        <div className="bp-row bp-toggles">
          <button type="button" onClick={() => setRun(run + 1)}><RotateCcw size={14}/> Replay loading</button>
          <label><input type="checkbox" checked={slow} onChange={e => setSlow(e.currentTarget.checked)}/> Slow motion</label>
          <label><input type="checkbox" checked={reduced} onChange={e => setReduced(e.currentTarget.checked)}/> Force reduced motion</label>
          <label><input type="checkbox" checked={!large} onChange={e => setLarge(!e.currentTarget.checked)}/> Site size</label>
        </div>
      </div>
    </main>
  )
}
