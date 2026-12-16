"use client"

import { useEffect, useRef, useState, useSyncExternalStore } from "react"
import type { BarbellEngine, View } from "./engine"
import { platesFor, type Weight } from "./plates"

export type BarbellProps = {
  /** Total weight including the 45 lb bar. */
  weight: number
  /** Skip animation and place plates directly. */
  reducedMotion?: boolean
  /** Start with an empty bar and wait. When released, the plates load. */
  hold?: boolean
  /** Play the first stack as a loading sequence from an empty bar. */
  intro?: boolean
  /** Animation speed multiplier; 1 is real time. */
  timeScale?: number
  view?: Partial<View>
  onSettled?: (stack: Weight[]) => void
  onEngine?: (engine: BarbellEngine | null) => void
  onFailure?: () => void
  className?: string
  label?: string
}

// Requests within this window collapse into the latest weight.
const settleInput = 110
const reduceQuery = "(prefers-reduced-motion: reduce)"
const watchMotion = (change: () => void) => {
  const media = window.matchMedia(reduceQuery)
  media.addEventListener("change", change)
  return () => media.removeEventListener("change", change)
}

export function Barbell({ weight, reducedMotion: forced = false, hold = false, intro = false, timeScale = 1, view,
  onSettled, onEngine, onFailure, className, label }: BarbellProps) {
  const prefers = useSyncExternalStore(watchMotion, () => window.matchMedia(reduceQuery).matches, () => false)
  const reducedMotion = forced || prefers
  const canvas = useRef<HTMLCanvasElement>(null)
  const [engine, setEngine] = useState<BarbellEngine | null>(null)
  const latest = useRef({ weight, reducedMotion, hold, intro, onSettled, onEngine, onFailure, view })
  const [failed, setFailed] = useState(false)
  useEffect(() => { latest.current = { weight, reducedMotion, hold, intro, onSettled, onEngine, onFailure, view } })

  // Create the WebGL scene once; three.js loads only where this renders.
  useEffect(() => {
    let disposed = false
    let observer: ResizeObserver | undefined
    let created: BarbellEngine | undefined
    const el = canvas.current!
    import("./engine").then(async ({ BarbellEngine }) => {
      const now = latest.current
      created = await BarbellEngine.create(el, {
        reducedMotion: now.reducedMotion, view: now.view,
        onSettled: stack => latest.current.onSettled?.(stack),
      })
      if (disposed) { created.dispose(); return }
      observer = new ResizeObserver(([entry]) => created!.resize(entry.contentRect.width, entry.contentRect.height))
      observer.observe(el)
      created.resize(el.clientWidth, el.clientHeight)
      const empty = !now.reducedMotion && (now.hold || now.intro)
      created.snap(empty ? [] : platesFor(now.weight))
      setEngine(created)
      now.onEngine?.(created)
    }).catch(() => {
      if (disposed) return
      setFailed(true)
      latest.current.onFailure?.()
    })
    return () => {
      disposed = true
      observer?.disconnect()
      latest.current.onEngine?.(null)
      created?.dispose()
    }
  }, [])

  // Weight changes load plates once input pauses; held bars wait.
  useEffect(() => {
    if (!engine || hold) return
    const delay = intro && engine.stack.length === 0 ? 380 : settleInput
    const timer = window.setTimeout(() => engine.setTarget(platesFor(weight)), delay)
    return () => window.clearTimeout(timer)
  }, [engine, weight, hold, intro])

  useEffect(() => { engine?.configure({ reducedMotion }) }, [engine, reducedMotion])
  useEffect(() => { engine?.configure({ timeScale }) }, [engine, timeScale])

  // The static plate summary is ready immediately. Let the chart play even
  // when this device cannot start WebGL or load the renderer.
  useEffect(() => {
    if (failed && !hold) latest.current.onSettled?.(platesFor(weight))
  }, [failed, hold, weight])

  const stack = platesFor(weight)
  const description = label ?? `Olympic barbell loaded to ${weight} pounds: ${stack.length ? stack.join(", ") + " pound plates" : "no plates"} on each side`
  return (
    <div className={"barbell" + (className ? " " + className : "") + (failed ? " failed" : "")}>
      <canvas ref={canvas} role="img" aria-label={description}/>
      {failed && <p className="barbell-fallback"><strong>{weight} lb</strong><span>{stack.length ? stack.join(" + ") + " per side" : "Empty bar"}</span></p>}
    </div>
  )
}
