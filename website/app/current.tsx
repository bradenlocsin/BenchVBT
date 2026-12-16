"use client"

import { useEffect, useRef } from "react"

type Point = { x: number; y: number }
const { sin, cos, PI } = Math
const tau = PI * 2

// An original, projected strip of fine filaments. Longitude follows the
// press, while the cross sections roll over to expose the underside.
export function Current({ motion }: { motion: boolean }) {
  const ref = useRef<HTMLCanvasElement>(null)
  const held = useRef({ time: 0, dx: 0, dy: 0 })
  useEffect(() => {
    const canvas = ref.current!
    const hero = canvas.parentElement!
    const ctx = canvas.getContext("2d", { alpha: true })
    if (!ctx) return
    let w = 1, h = 1, small = false, frame = 0, prev = 0
    let { time, dx, dy } = held.current
    let visible = true, aimX = dx, aimY = dy
    let seed = 423
    const rand = () => (seed = seed * 16807 % 2147483647) / 2147483647
    const dust = Array.from({ length: 375 }, () => ({
      x: rand(), y: rand(), size: rand(), rate: rand(), phase: rand() * tau,
    }))
    const paths = Array.from({ length: 88 }, () => ({
      u: rand(), v: rand() * 2 - 1, length: rand() ** 2, rate: rand(), light: rand(),
    }))
    const point = (u: number, v: number, t: number): Point => {
      const k = 0.5 + 0.5 * sin(t * .39 + u * 4.1)
      const sweep = .5 + .5 * cos((u - .2) * PI * 1.275)
      const turn = sin(6.6 * u - 1.7 + t * .22) * .64
      const width = .138 + .047 * cos(t * .33 + u * 7.4) + .023 * k
      const z = v * cos(5.8 * u + .5 + turn) * .9
      const section = (sin((u - .16) * 5 + 1.66 + turn) * v + .42 * sin(2.9 * v + u * 8 + turn) + v * v * .28)
      const height = .205 + .647 * sweep + .035 * sin(u * 10.6 + t * .32 + v * .45) + section * width
      const x = u - z * .077 + .013 * sin(v * 2.9 + 7.4 * u - .19 * t) + dx * .016 * (1 + z)
      const y = height + dy * .03 * (1 - z)
      return {
        x: x * w,
        y: small ? h * (.565 + y * .39 - .077 * (1 - x) ** 2) : y * h,
      }
    }

    function paint(tick: number) {
      const c = ctx!
      if (motion && visible && !document.hidden) frame = requestAnimationFrame(paint)
      if (tick > 0 && tick - prev < (small ? 32 : 23)) return
      time += tick && prev ? Math.min(66, tick - prev) / 1000 : 0
      prev = tick
      dx += (aimX - dx) * .055
      dy += (aimY - dy) * .055
      const t = time
      c.clearRect(0, 0, w, h)

      // Different depths of starlight and dust in the studio backdrop.
      for (const d of dust) {
        if (small && d.y < .42) continue
        c.fillStyle = d.phase > 4 ? "#80d3ff" : "#a8fdeb"
        c.globalAlpha = (.06 + d.size ** 5 * .48) * (.78 + .22 * sin(d.phase + t * d.rate))
        const x = (d.x + (t * .0009 + dx * .013) * d.rate + 1) % 1
        const y = d.y + .013 * dy * d.rate + .008 * sin(d.phase + t * .3)
        const r = .5 + d.size ** 4 * 1.25
        c.fillRect(x * w, y * h, r, r)
      }
      const gradient = c.createLinearGradient(0, 0, w, 0)
      gradient.addColorStop(0, "#269d95")
      gradient.addColorStop(.29, "#43e8b7")
      gradient.addColorStop(.56, "#5ffad7")
      gradient.addColorStop(.76, "#42cbe0")
      gradient.addColorStop(1, "#46a5ff")
      c.globalCompositeOperation = "lighter"
      c.strokeStyle = gradient
      const longitudes = small ? 74 : 122
      const lines = small ? 42 : 55
      const points: Point[][] = []

      for (let j = 0; j <= lines; j++) {
        const v = j / lines * 2 - 1
        const row: Point[] = []
        points.push(row)
        c.beginPath()
        for (let i = 0; i <= longitudes; i++) {
          const p = point(i / longitudes * 1.32 - .16, v, t)
          row.push(p)
          if (!i) c.moveTo(p.x, p.y)
          else c.lineTo(p.x, p.y)
        }
        c.lineWidth = j % 6 === 0 ? .9 : .63
        c.globalAlpha = (.18 + .12 * cos(3 * v + t * .44)) * (.67 + .33 * cos(j * 1.1)) + .067
        c.stroke()
      }
      c.lineWidth = .6
      c.globalAlpha = .206
      c.beginPath()
      for (let i = 0; i <= longitudes; i++) {
        for (let j = 0; j <= lines; j++) {
          const p = points[j][i]
          if (!j) c.moveTo(p.x, p.y)
          else c.lineTo(p.x, p.y)
        }
      }
      c.stroke()

      // A brighter data trace with a soft halo and a few sample markers.
      const trace = points[Math.round(lines * .45)]
      c.beginPath()
      trace.forEach((p, i) => i ? c.lineTo(p.x, p.y) : c.moveTo(p.x, p.y))
      for (const [width, light] of [[16, .029], [6, .091], [1.55, .68]]) {
        c.lineWidth = width
        c.globalAlpha = light
        c.stroke()
      }
      // Pulses slide along the central line between readings.
      const phase = (t / 6.78) % 1
      for (let n = 0; n < 3; n++) {
        const phaseU = (phase + n / 3) % 1
        const p = point(phaseU * 1.32 - .16, Math.round(lines * .45) / lines * 2 - 1, t)
        c.fillStyle = phaseU < .58 ? "#92ffcf" : "#60dbff"
        for (const [radius, light] of [[12, .04], [7, .095], [4, .29], [2, .95]]) {
          c.globalAlpha = light
          c.beginPath()
          c.arc(p.x, p.y, radius, 0, tau)
          c.fill()
        }
      }
      for (const p of paths) {
        if (small && p.light < .35) continue
        const u = (p.u + t * (.018 + p.rate * .038)) % 1.3 - .15
        const pt = point(u, p.v, t)
        const end = point(u - .005 - p.length * .023, p.v, t)
        const a = .43 + .28 * sin(u * 16 + p.v * 4 + t) + p.light * .27
        c.strokeStyle = gradient
        c.globalAlpha = a * .82
        c.lineWidth = .45 + p.length * .55
        c.beginPath()
        c.moveTo(end.x, end.y)
        c.lineTo(pt.x, pt.y)
        c.stroke()
        c.fillStyle = "#aeedff"
        c.globalAlpha = a
        c.beginPath()
        c.arc(pt.x, pt.y, .49 + p.length * 1.16, 0, tau)
        c.fill()
      }
      c.globalAlpha = 1
      c.globalCompositeOperation = "source-over"
    }

    const restart = () => {
      cancelAnimationFrame(frame)
      prev = 0
      if (visible && !document.hidden) paint(0)
    }
    const resize = () => {
      w = canvas.clientWidth
      h = canvas.clientHeight
      small = w <= 800
      const dpr = Math.min(2, window.devicePixelRatio || 1, Math.sqrt(3350000 / Math.max(1,w*h)))
      canvas.width = Math.round(w * dpr)
      canvas.height = Math.round(h * dpr)
      ctx.setTransform(dpr, 0, 0, dpr, 0, 0)
      restart()
    }
    const move = (e: PointerEvent) => {
      if (e.pointerType !== "mouse" || !motion) return
      const rect = hero.getBoundingClientRect()
      aimX = (e.clientX - rect.left) / w * 2 - 1
      aimY = (e.clientY - rect.top) / h * 2 - 1
    }
    const center = () => { aimX = 0; aimY = 0 }
    const monitor = new IntersectionObserver(([entry]) => {
      visible = entry.isIntersecting
      restart()
    })
    const sizing = new ResizeObserver(resize)
    resize()
    monitor.observe(hero)
    sizing.observe(canvas)
    hero.addEventListener("pointermove", move)
    hero.addEventListener("pointerleave", center)
    document.addEventListener("visibilitychange", restart)
    return () => {
      cancelAnimationFrame(frame)
      held.current = { time, dx, dy }
      monitor.disconnect()
      sizing.disconnect()
      hero.removeEventListener("pointermove", move)
      hero.removeEventListener("pointerleave", center)
      document.removeEventListener("visibilitychange", restart)
    }
  }, [motion])
  return <canvas ref={ref} className="current" aria-hidden="true" />
}
