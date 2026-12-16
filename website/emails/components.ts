// Repvel email components. Each returns a Block: an HTML fragment that the
// layout places in a padded canvas cell, plus its plain-text counterpart.
// Every essential style is inline. Classes only hook the optional <style>
// rules in layout.ts (mobile, dark-mode restatement, Outlook, print).
import { color, font, site, TEXT_WIDTH } from "./tokens.ts"
import { esc, href, indent, wrap } from "./text.ts"

export type Inline = string | { text: string; href: string } | { strong: string }
export type Rich = string | readonly Inline[]

export type Block = {
  html: string
  // Plain-text counterpart. An empty string leaves the block out of the text part.
  text: string
  // Space above the block, in px.
  gap: number
  // Join to the previous text block with a single newline instead of a blank line.
  tight?: boolean
}

export type BlockOptions = { gap?: number; text?: string; tight?: boolean }

const TEXT = "mso-line-height-rule:exactly;"
const sans = (size: number, line: number, weight = 400, tracking = "0") =>
  `font-family:${font.sans};font-size:${size}px;line-height:${line}px;font-weight:${weight};letter-spacing:${tracking};${TEXT}`
const mono = (size: number, line: number, tracking: string) =>
  `font-family:${font.mono};font-size:${size}px;line-height:${line}px;font-weight:400;letter-spacing:${tracking};text-transform:uppercase;${TEXT}`
const TABLE = 'role="presentation" cellpadding="0" cellspacing="0" border="0"'

function block(html: string, text: string, gap: number, options: BlockOptions = {}): Block {
  return { html, text: options.text ?? text, gap: options.gap ?? gap, tight: options.tight }
}

// A 1 px rule that renders in every client, including classic Outlook.
function rule(fill: string, className: string, width?: number) {
  const size = width ? `width="${width}" style="width:${width}px"` : 'width="100%" style="width:100%"'
  return `<table ${TABLE} ${size}><tr>` +
    `<td class="${className}" height="1" bgcolor="${fill}" style="height:1px;line-height:1px;font-size:0;background-color:${fill};mso-line-height-rule:exactly">&nbsp;</td>` +
    `</tr></table>`
}

// ---- Inline rich text -------------------------------------------------------

type LinkStyle = { className: string; color: string }
const bodyLink: LinkStyle = { className: "x-accent", color: color.accent }
const fineLink: LinkStyle = { className: "x-fine", color: color.fine }

function richHtml(value: Rich, link: LinkStyle = bodyLink): string {
  const parts = typeof value === "string" ? [value] : value
  return parts.map(part => {
    if (typeof part === "string") return esc(part)
    if ("strong" in part) {
      return `<strong class="x-strong" style="font-weight:600;color:${color.strong}">${esc(part.strong)}</strong>`
    }
    return `<a class="${link.className}" href="${href(part.href)}" style="color:${link.color};text-decoration:underline;text-underline-offset:3px">${esc(part.text)}</a>`
  }).join("")
}

// Links become "label (url)" unless the label already is the address.
function richText(value: Rich): string {
  const parts = typeof value === "string" ? [value] : value
  return parts.map(part => {
    if (typeof part === "string") return part
    if ("strong" in part) return part.strong
    const bare = part.href.replace(/^mailto:/, "").replace(/^https:\/\//, "").replace(/\/$/, "")
    return bare === part.text ? part.text : `${part.text} (${part.href})`
  }).join("")
}

// ---- Hero ------------------------------------------------------------------

// Mono uppercase label with a short mint rule, as on the site. One per email.
export function eyebrow(label: string): Block {
  const html = `<table ${TABLE}><tr>` +
    `<td width="24" valign="middle" style="width:24px">${rule(color.accent, "x-rule-accent", 24)}</td>` +
    `<td width="12" style="width:12px;font-size:0;line-height:0">&nbsp;</td>` +
    `<td valign="middle"><p class="x-accent" style="margin:0;${mono(12, 18, "1.4px")}color:${color.accent}">${esc(label)}</p></td>` +
    `</tr></table>`
  return block(html, "", 48)
}

export type Headline = {
  // Plain words, for example "You’re on the".
  text: string
  // The final 1–3 words including the full stop, for example "waitlist.".
  accent: string
  // Break the line before the accent. Only when the plain part is 3+ words.
  breakBeforeAccent?: boolean
}

// The one <h1>. Plain statement plus an italic serif mint accent phrase.
export function headline({ text, accent, breakBeforeAccent }: Headline): Block {
  const html = `<h1 class="x-h1 x-strong" style="margin:0;${sans(36, 42, 600, "-1.2px")}color:${color.strong}">` +
    esc(text) + (breakBeforeAccent ? "<br>" : " ") +
    `<em class="x-h1-em x-serif x-accent" style="font-family:${font.serif};font-style:italic;font-weight:400;font-size:40px;line-height:42px;letter-spacing:-0.6px;color:${color.accent}">${esc(accent)}</em>` +
    `</h1>`
  return block(html, `${text} ${accent}`, 18)
}

// The first paragraph under the headline. At most two sentences.
export function lead(value: Rich, options: BlockOptions = {}): Block {
  const html = `<p class="x-lead x-body" style="margin:0;${sans(18, 29, 400, "-0.1px")}color:${color.body}">${richHtml(value)}</p>`
  return block(html, wrap(richText(value)), 20, options)
}

// ---- Body ------------------------------------------------------------------

export function paragraph(value: Rich, options: BlockOptions & { tone?: "body" | "muted" } = {}): Block {
  const tone = options.tone === "muted" ? color.muted : color.body
  const html = `<p class="${options.tone === "muted" ? "x-muted" : "x-body"}" style="margin:0;${sans(16, 26)}color:${tone}">${richHtml(value)}</p>`
  return block(html, wrap(richText(value)), 16, options)
}

// Section heading (h2). No accent phrase. Uppercase line in plain text.
export function heading(value: string, options: BlockOptions = {}): Block {
  const html = `<h2 class="x-strong" style="margin:0;${sans(20, 28, 600, "-0.4px")}color:${color.strong}">${esc(value)}</h2>`
  return block(html, value.toUpperCase(), 40, options)
}

export type Step = {
  // 2–5 words, starting with a verb or naming a state.
  title: string
  // 1–2 sentences.
  body: Rich
  // Optional nested block, usually a callout(), shown under the body.
  detail?: Block
}

// Numbered steps (01, 02 …). Tables for layout, list roles for screen readers.
export function steps(items: readonly Step[], options: BlockOptions = {}): Block {
  const html = `<div role="list">` + items.map((item, i) => {
    const number = String(i + 1).padStart(2, "0")
    const detail = item.detail
      ? `<tr><td style="padding-top:${item.detail.gap}px">${item.detail.html}</td></tr>`
      : ""
    return `<div role="listitem">` +
      `<table ${TABLE} width="100%" style="width:100%"><tr>` +
      `<td width="40" valign="top" class="x-accent" style="width:40px;padding-top:${i ? 24 : 0}px;${mono(13, 24, "1px")}color:${color.accent}">${number}</td>` +
      `<td valign="top" style="padding-top:${i ? 24 : 0}px">` +
      `<table ${TABLE} width="100%" style="width:100%">` +
      `<tr><td><p class="x-strong" style="margin:0;${sans(16, 24, 600, "-0.2px")}color:${color.strong}">${esc(item.title)}</p></td></tr>` +
      `<tr><td style="padding-top:4px"><p class="x-muted" style="margin:0;${sans(15, 24)}color:${color.muted}">${richHtml(item.body)}</p></td></tr>` +
      detail +
      `</table></td></tr></table></div>`
  }).join("") + `</div>`
  const text = items.map((item, i) => {
    const lines = [`${i + 1}. ${item.title}`, wrap(richText(item.body), TEXT_WIDTH, "   ")]
    if (item.detail?.text) lines.push(indent(item.detail.text, "   "))
    return lines.join("\n")
  }).join("\n\n")
  return block(html, text, 20, options)
}

// Short parallel facts with no order. At most five.
export function bullets(items: readonly Rich[], options: BlockOptions = {}): Block {
  const html = `<div role="list">` + items.map((item, i) =>
    `<div role="listitem"><table ${TABLE} width="100%" style="width:100%"><tr>` +
    `<td width="20" valign="top" style="width:20px;padding-top:${(i ? 8 : 0) + 10}px">` +
    `<table ${TABLE}><tr><td class="x-rule-accent" width="6" height="6" bgcolor="${color.accent}" style="width:6px;height:6px;font-size:0;line-height:0;border-radius:2px;background-color:${color.accent}">&nbsp;</td></tr></table></td>` +
    `<td valign="top" style="padding-top:${i ? 8 : 0}px"><p class="x-body" style="margin:0;${sans(16, 26)}color:${color.body}">${richHtml(item)}</p></td>` +
    `</tr></table></div>`).join("") + `</div>`
  const text = items.map(item => wrap("- " + richText(item), TEXT_WIDTH).replace(/\n/g, "\n  ")).join("\n")
  return block(html, text, 16, options)
}

export type InfoRow = { key: string; value: string }

// Key–value facts (requirements, dates, references). Values are facts only.
// Keys are written in normal case; CSS uppercases them in HTML.
export function infoRows(rows: readonly InfoRow[], options: BlockOptions & { onSurface?: boolean } = {}): Block {
  const line = options.onSurface === false ? color.hairline : color.hairlineOnSurface
  const html = `<table ${TABLE} width="100%" style="width:100%">` + rows.map((row, i) => {
    const top = i === 0 ? 4 : 12
    const bottom = i === rows.length - 1 ? 0 : 12
    const border = i === 0 ? "" : `border-top:1px solid ${line};`
    return `<tr>` +
      `<td class="x-stack x-key x-fine" width="40%" valign="top" style="width:40%;padding:${top + 3}px 12px ${bottom}px 0;${border}${mono(12, 18, "1.2px")}color:${color.fine}">${esc(row.key)}</td>` +
      `<td class="x-stack x-val x-strong" align="right" valign="top" style="padding:${top}px 0 ${bottom}px;text-align:right;${border}${sans(15, 22, 600, "-0.1px")}font-variant-numeric:tabular-nums;color:${color.strong}">${esc(row.value)}</td>` +
      `</tr>`
  }).join("") + `</table>`
  const text = rows.map(row => `- ${row.key}: ${row.value}`).join("\n")
  return block(html, text, 16, options)
}

export type Callout = {
  label: string
  variant?: "info" | "neutral" | "caution"
  body?: Rich
  rows?: readonly InfoRow[]
  // Include the label as an uppercase line in plain text (default true).
  textLabel?: boolean
}

// A boxed notice. At most two per email; never nested.
export function callout(callout: Callout, options: BlockOptions = {}): Block {
  const variant = callout.variant ?? "info"
  const labelColor = variant === "caution" ? color.caution : variant === "neutral" ? color.fine : color.accent
  const labelClass = variant === "caution" ? "x-caution" : variant === "neutral" ? "x-fine" : "x-accent"
  const parts: string[] = []
  const texts: string[] = []
  if (callout.textLabel !== false) texts.push(callout.label.toUpperCase())
  if (callout.body) {
    parts.push(`<tr><td style="padding-top:8px"><p class="x-body" style="margin:0;${sans(15, 24)}color:${color.body}">${richHtml(callout.body)}</p></td></tr>`)
    texts.push(wrap(richText(callout.body)))
  }
  if (callout.rows) {
    const rows = infoRows(callout.rows)
    parts.push(`<tr><td style="padding-top:8px">${rows.html}</td></tr>`)
    texts.push(rows.text)
  }
  const html = `<table ${TABLE} width="100%" class="x-surface" bgcolor="${color.surface}" style="width:100%;border-collapse:separate;background-color:${color.surface};border:1px solid ${color.surfaceBorder};border-radius:12px">` +
    `<tr><td class="x-callout" style="padding:20px 24px">` +
    `<table ${TABLE} width="100%" style="width:100%">` +
    `<tr><td><p class="${labelClass}" style="margin:0;${mono(12, 18, "1.2px")}color:${labelColor}">${esc(callout.label)}</p></td></tr>` +
    parts.join("") +
    `</table></td></tr></table>`
  return block(html, texts.join("\n"), 24, options)
}

// ---- Actions ---------------------------------------------------------------

export type Button = {
  // Verb first, 1–3 words, sentence case.
  label: string
  href: string
  // Show "Or copy this link:" with the URL under the button (critical links).
  showUrl?: boolean
}

// The one primary button. Mark Robbins' padded link: the whole area is
// clickable everywhere, classic Outlook gets padding from the mso spacers and
// draws square corners. No VML and no role="button".
export function button(button: Button, options: BlockOptions = {}): Block {
  const link = href(button.href)
  let html = `<table ${TABLE} class="x-btn-wrap"><tr><td align="center" style="border-radius:10px">` +
    `<a class="x-btn" href="${link}" style="display:inline-block;background-color:${color.buttonBg};border:1px solid ${color.buttonBorder};border-radius:10px;${sans(16, 20, 600, "-0.2px")}color:${color.buttonText};text-decoration:none;text-underline-color:${color.buttonBg};padding:16px 28px;mso-padding-alt:0;text-align:center">` +
    `<!--[if mso]><i style="mso-font-width:175%;mso-text-raise:32pt" hidden>&emsp;</i><span style="mso-text-raise:16pt;"><![endif]-->` +
    esc(button.label) +
    `<!--[if mso]></span><i style="mso-font-width:175%;" hidden>&emsp;&#8203;</i><![endif]-->` +
    `</a></td></tr></table>`
  if (button.showUrl) {
    html += `<p class="x-fine" style="margin:0;padding-top:16px;${sans(14, 22)}color:${color.fine}">Or copy this link:<br>` +
      `<a class="x-fine" href="${link}" style="color:${color.fine};text-decoration:underline;word-break:break-all">${esc(button.href)}</a></p>`
  }
  return block(html, `${button.label}: ${button.href}`, 24, options)
}

// A standalone lower-priority link on its own line. At most two per email.
export function secondaryLink(link: { label: string; href: string }, options: BlockOptions = {}): Block {
  const html = `<p style="margin:0;${sans(15, 22, 600, "-0.1px")}"><a class="x-accent" href="${href(link.href)}" style="color:${color.accent};text-decoration:none">${esc(link.label)}&nbsp;&rarr;</a></p>`
  return block(html, `${link.label}: ${link.href}`, 16, options)
}

// ---- Structure -------------------------------------------------------------

// Separates the main content from the removal line and sign-off. Never between steps.
export function divider(options: BlockOptions = {}): Block {
  return block(rule(color.hairline, "x-rule"), "", 40, options)
}

// Signs as the brand, never a person.
export function signature(options: BlockOptions & { thanks?: boolean } = {}): Block {
  const thanks = options.thanks
    ? `<p class="x-body" style="margin:0 0 4px;${sans(16, 24)}color:${color.body}">Thanks,</p>`
    : ""
  const html = thanks +
    `<p class="x-strong" style="margin:0;${sans(16, 24, 600)}color:${color.strong}">Repvel</p>` +
    `<p style="margin:0;${sans(15, 22)}"><a class="x-accent" href="${site.origin}" style="color:${color.accent};text-decoration:underline;text-underline-offset:3px">repvel.app</a></p>`
  return block(html, (options.thanks ? "Thanks,\n" : "") + `Repvel\n${site.origin}`, 24, options)
}

// ---- Header and footer (used by the layout) --------------------------------

// App-icon tile plus a live-text wordmark, so the header still says "Repvel"
// with images off. The icon is decorative (alt="") because the adjacent text
// already names the brand, and it is not a link, to avoid an empty link name.
export function header(): string {
  return `<table ${TABLE}><tr>` +
    `<td width="32" valign="middle" style="width:32px">` +
    `<img src="${site.icon}" width="32" height="32" alt="" style="display:block;width:32px;height:32px;border:0;outline:none;text-decoration:none"></td>` +
    `<td width="10" style="width:10px;font-size:0;line-height:0">&nbsp;</td>` +
    `<td valign="middle"><p class="x-strong" style="margin:0;${sans(22, 28, 700, "-0.8px")}color:${color.strong}">Repvel</p></td>` +
    `</tr></table>`
}

export type Footer = {
  // Why the reader got this email: the trigger and the sending address.
  reason: Rich
  // Defaults to Privacy policy and Support.
  links?: readonly { label: string; href: string }[]
  // Copyright year. Defaults to the current UTC year.
  year?: number
}

export function footer(footer: Footer): { html: string; text: string } {
  const links = footer.links ?? [
    { label: "Privacy policy", href: site.privacy },
    { label: "Support", href: site.support },
  ]
  const year = footer.year ?? new Date().getUTCFullYear()
  const line = (inner: string, last = false) =>
    `<p class="x-fine" style="margin:0 0 ${last ? 0 : 8}px;${sans(14, 22)}color:${color.fine}">${inner}</p>`
  const html = line(richHtml(footer.reason, fineLink)) +
    line(links.map(link =>
      `<a class="x-fine" href="${href(link.href)}" style="color:${color.fine};text-decoration:underline">${esc(link.label)}</a>`,
    ).join(`<span style="color:${color.separator}">&nbsp;&middot;&nbsp;</span>`)) +
    line(`&copy;&nbsp;${year} Repvel`, true)
  const text = [wrap(richText(footer.reason)), ...links.map(link => `${link.label}: ${link.href}`)].join("\n")
  return { html, text }
}
