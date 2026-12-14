// Render the static link preview with the same mark, sample and device as the site.
import { readFileSync, writeFileSync } from "node:fs"
import { Resvg, initWasm } from "@resvg/resvg-wasm"
import sharp from "sharp"
import opentype from "@shuding/opentype.js"

await initWasm(readFileSync("node_modules/@resvg/resvg-wasm/index_bg.wasm"))
const type = readFileSync("node_modules/next/dist/compiled/@vercel/og/Geist-Regular.ttf")
const housing = (await sharp("public/assets/watch.webp").png().toBuffer()).toString("base64")
const mark = readFileSync("public/favicon.svg","utf8").match(/<g transform[\s\S]*?<\/g>/)[0]
const wave = Array.from({ length: 44 }, (_, i) => {
  const v = i / 22 - 1
  return '<path stroke-width="' + (i === 22 ? 2.4 : .82) + '" opacity="' + (i === 22 ? .88 : .21) +
    '" d="M -18 ' + (483 + v * 91) + ' C 520 ' + (708 - v * 222) + ' 717 ' +
    (105 + v * 330) + ' 1230 ' + (140 - v * 118) + '"/>'
}).join("")
const bars = [132,136,125,117,121,109,81,85,73,33].map((h,i) =>
  '<rect x="' + (56 + i * 49) + '" y="' + (565 - (i > 7 ? 13 : h)) + '" width="36" height="' + (i > 7 ? 13 : h) +
    '" rx="9" fill="' + (i > 7 ? "#293038" : i < 3 ? "#54eabe" : "#5acbf0") + '"/>'
).join("")

const svg = `<svg width="1200" height="630" xmlns="http://www.w3.org/2000/svg" xmlns:xlink="http://www.w3.org/1999/xlink">
<defs>
  <radialGradient id="bg" cx=".76" cy=".46" r=".73"><stop stop-color="#123542"/><stop offset=".8" stop-color="#080d12"/></radialGradient>
  <linearGradient id="wave"><stop stop-color="#24a79c"/><stop offset=".51" stop-color="#65f7cf"/><stop offset="1" stop-color="#4daeff"/></linearGradient>
</defs>
<rect width="1200" height="630" fill="url(#bg)"/>
<g stroke="url(#wave)" fill="none">${wave}</g>
<g fill="white" font-family="Geist">
  <g transform="translate(59 168) scale(.95)">${mark}</g>
  <text x="198" y="286" font-size="139" letter-spacing="-7" stroke="white" stroke-width="4">Repvel</text>
  <text x="82" y="372" fill="#74f7cf" font-size="42" letter-spacing="-1.6">Rep speed on Apple Watch</text>
  <g transform="translate(654 67) scale(.399) rotate(7 627 627)">
    <image width="1254" height="1254" xlink:href="data:image/png;base64,${housing}"/>
    <g transform="matrix(.974 .067 -.12 1 246 199)">
      <g transform="translate(162 55) scale(.57)">${mark}</g>
      <text x="244" y="115" font-size="59" stroke="white" stroke-width="1.8" letter-spacing="-1.7">Repvel</text>
      <g text-anchor="middle">
        <text x="297" y="215" fill="#5ce9bb" font-size="41" letter-spacing="4">BENCH PRESS</text>
        <text x="247" y="380" font-size="166" letter-spacing="-7" stroke="white" stroke-width="5">0.41</text>
        <text x="479" y="379" font-size="54" fill="#b4bec3">m/s</text>
        ${bars}
        <text x="294" y="651" font-size="56" stroke="white" stroke-width="1">225 lb · 8 reps</text>
      </g>
    </g>
  </g>
</g>
</svg>`
// Convert this small set of labels to glyph paths for consistent rasterization.
const font = opentype.parse(Uint8Array.from(type).buffer)
const outlined = svg.replace(/<text (.*?)>([^<]+)<\/text>/g, (_all, attrs, label) => {
  const read = (name) => new RegExp('(?:^| )' + name + '="([^"]+)"').exec(attrs)?.[1]
  const size = Number(read('font-size'))
  const opts = { letterSpacing: Number(read('letter-spacing') || 0) / size }
  const offset = Number(read('y')) >= 200 && Number(read('x')) !== 198 && Number(read('x')) !== 82
    ? font.getAdvanceWidth(label, size, opts) / 2 : 0
  const d = font.getPath(label, Number(read('x')) - offset, Number(read('y')), size, opts).toPathData(2)
  return '<path ' + attrs + ' d="' + d + '" />'
})
const card = new Resvg(outlined)
const image = card.render()
writeFileSync("public/assets/repvel-social.png",image.asPng())
image.free()
card.free()
