// The Repvel email frame: head, styles, preheader, header, hero, blocks and
// footer. Returns the subject with matching HTML and plain-text parts.
import { color, font, layout, light, site } from "./tokens.ts"
import { esc } from "./text.ts"
import { eyebrow, footer as renderFooter, header, headline as renderHeadline, lead as renderLead } from "./components.ts"
import type { Block, Footer, Headline, Rich } from "./components.ts"

export type EmailContent = {
  // Sentence case, at most 50 characters, no emoji or exclamation marks.
  subject: string
  // 40–90 characters. Adds to the subject instead of repeating it.
  preheader: string
  // 1–3 words, for example "Early access".
  eyebrow: string
  headline: Headline
  // At most two sentences.
  lead: Rich
  blocks: readonly Block[]
  footer: Footer
  // First line of the plain-text part. Defaults to the headline.
  textTitle?: string
}

export type RenderedEmail = { subject: string; html: string; text: string }

const CANVAS = `bgcolor="${color.canvas}"`
const TABLE = 'role="presentation" cellpadding="0" cellspacing="0" border="0"'

// Style block 1: core and responsive. Enhancements only; the email reads
// correctly with every <style> block removed (Gmail mobile web, GANGA).
const coreCss =
  ":root{color-scheme:light dark;supported-color-schemes:light dark}" +
  `body{margin:0 !important;padding:0 !important;width:100% !important;background-color:${color.canvas}}` +
  "table,td{mso-table-lspace:0pt;mso-table-rspace:0pt}" +
  "img{-ms-interpolation-mode:bicubic}" +
  "@media (max-width:620px){" +
  `.x-pad{padding-left:${layout.padMobile}px !important;padding-right:${layout.padMobile}px !important}` +
  ".x-h1{font-size:30px !important;line-height:36px !important;letter-spacing:-1px !important}" +
  ".x-h1-em{font-size:34px !important;line-height:36px !important}" +
  ".x-lead{font-size:17px !important;line-height:27px !important}" +
  ".x-callout{padding:18px 20px !important}" +
  ".x-btn-wrap{width:100% !important}" +
  ".x-btn{display:block !important}" +
  "}" +
  "@media (max-width:480px){" +
  ".x-stack{display:block !important;width:100% !important;text-align:left !important}" +
  ".x-key{padding-right:0 !important;padding-bottom:2px !important}" +
  ".x-val{padding-top:0 !important;border-top:0 !important}" +
  "}" +
  // Browsers skip background colours when printing, so print dark-on-white.
  "@media print{" +
  `.x-canvas{background-color:${light.canvas} !important}` +
  `.x-surface{background-color:${light.surface} !important;border-color:${light.hairline} !important}` +
  `.x-rule{background-color:${light.hairline} !important}` +
  `.x-rule-accent{background-color:${light.accent} !important}` +
  `.x-strong{color:${light.strong} !important}` +
  `.x-body,.x-muted{color:${light.body} !important}` +
  `.x-fine{color:${light.fine} !important}` +
  `.x-accent{color:${light.accent} !important}` +
  `.x-caution{color:${light.caution} !important}` +
  `.x-btn{border-color:${light.accent} !important}` +
  "}"

const textColors: readonly (readonly [string, string])[] = [
  ["x-strong", color.strong], ["x-body", color.body], ["x-muted", color.muted],
  ["x-fine", color.fine], ["x-accent", color.accent], ["x-caution", color.caution],
]

// Style block 2: the same dark colours restated for clients that apply their
// own, Outlook.com / new Outlook originals (data-ogsc = text colour,
// data-ogsb = background) and iOS data detectors.
const darkCss =
  "@media (prefers-color-scheme:dark){" +
  `.x-canvas{background-color:${color.canvas} !important}` +
  `.x-surface{background-color:${color.surface} !important}` +
  textColors.map(([cls, hex]) => `.${cls}{color:${hex} !important}`).join("") +
  `.x-btn{background-color:${color.buttonBg} !important;color:${color.buttonText} !important}` +
  "}" +
  textColors.map(([cls, hex]) => `[data-ogsc] .${cls}{color:${hex} !important}`).join("") +
  `[data-ogsc] .x-btn{color:${color.buttonText} !important}` +
  `[data-ogsb] .x-canvas{background-color:${color.canvas} !important}` +
  `[data-ogsb] .x-surface{background-color:${color.surface} !important}` +
  `[data-ogsb] .x-btn{background-color:${color.buttonBg} !important}` +
  "a[x-apple-data-detectors]{color:inherit !important;text-decoration:none !important;font-size:inherit !important;font-family:inherit !important;font-weight:inherit !important;line-height:inherit !important}"

// Style block 3: web fonts. Hidden from classic Outlook, which would fall
// back to Times New Roman. Gmail, Yahoo and Outlook.com ignore it.
const fontCss = "@media screen{" +
  `@font-face{font-family:'Geist';src:url('${site.fonts.sans}') format('woff2');font-weight:100 900;font-style:normal}` +
  `@font-face{font-family:'Instrument Serif';src:url('${site.fonts.serif}') format('woff2');font-weight:400;font-style:italic}` +
  `@font-face{font-family:'Geist Mono';src:url('${site.fonts.mono}') format('woff2');font-weight:400;font-style:normal}` +
  "}"

const msoCss = "body,table,td,p,a,span,h1,h2{font-family:'Segoe UI',Arial,sans-serif !important}" +
  ".x-serif{font-family:Georgia,'Times New Roman',serif !important}"

// Hidden inbox preview text plus filler, so clients don't pull body copy in.
function preheader(value: string) {
  return `<div style="display:none;font-size:1px;line-height:1px;max-height:0;max-width:0;opacity:0;overflow:hidden;mso-hide:all;color:${color.canvas}">` +
    esc(value) + "&#847;&zwnj;&nbsp;".repeat(90) + "</div>"
}

// A full-width canvas row in the 600 px container.
function row(inner: string, top: number, bottom = 0) {
  return `<tr><td class="x-pad x-canvas" ${CANVAS} style="padding:${top}px ${layout.pad}px ${bottom}px;background-color:${color.canvas}">${inner}</td></tr>`
}

function hairline() {
  return `<table ${TABLE} width="100%" style="width:100%"><tr><td class="x-rule" height="1" bgcolor="${color.hairline}" style="height:1px;line-height:1px;font-size:0;background-color:${color.hairline};mso-line-height-rule:exactly">&nbsp;</td></tr></table>`
}

export function renderEmail(content: EmailContent): RenderedEmail {
  const top = [eyebrow(content.eyebrow), renderHeadline(content.headline), renderLead(content.lead)]
  const foot = renderFooter(content.footer)
  const rows = [
    row(header(), 32, 28),
    row(hairline(), 0),
    ...[...top, ...content.blocks].map(block => row(block.html, block.gap)),
    row(hairline(), 40),
    row(foot.html, 28, 48),
  ]

  const html = [
    "<!DOCTYPE html>",
    '<html lang="en" dir="ltr" xmlns="http://www.w3.org/1999/xhtml" xmlns:v="urn:schemas-microsoft-com:vml" xmlns:o="urn:schemas-microsoft-com:office:office">',
    "<head>",
    '<meta charset="utf-8">',
    '<meta name="viewport" content="width=device-width,initial-scale=1">',
    '<meta name="x-apple-disable-message-reformatting">',
    '<meta name="format-detection" content="telephone=no,date=no,address=no,email=no,url=no">',
    '<meta name="color-scheme" content="light dark">',
    '<meta name="supported-color-schemes" content="light dark">',
    `<title>${esc(content.subject)}</title>`,
    "<!--[if mso]><noscript><xml><o:OfficeDocumentSettings><o:PixelsPerInch>96</o:PixelsPerInch></o:OfficeDocumentSettings></xml></noscript><![endif]-->",
    `<style>${coreCss}</style>`,
    `<style>${darkCss}</style>`,
    `<!--[if !mso]><!--><style>${fontCss}</style><!--<![endif]-->`,
    `<!--[if mso]><style>${msoCss}</style><![endif]-->`,
    "</head>",
    `<body class="x-canvas" ${CANVAS} style="margin:0;padding:0;width:100%;background-color:${color.canvas};font-family:${font.sans};-webkit-text-size-adjust:100%;-ms-text-size-adjust:100%;word-spacing:normal">`,
    preheader(content.preheader),
    `<table ${TABLE} width="100%" class="x-canvas" ${CANVAS} style="width:100%;background-color:${color.canvas}"><tr>`,
    `<td align="center" class="x-canvas" ${CANVAS} style="background-color:${color.canvas}">`,
    `<!--[if mso]><table ${TABLE} width="${layout.width}" align="center"><tr><td><![endif]-->`,
    `<table ${TABLE} width="100%" align="center" class="x-canvas" ${CANVAS} style="width:100%;max-width:${layout.width}px;margin:0 auto;background-color:${color.canvas}">`,
    ...rows,
    "</table>",
    "<!--[if mso]></td></tr></table><![endif]-->",
    "</td></tr></table>",
    "</body>",
    "</html>",
  ].join("\n")

  const parts: string[] = [content.textTitle ?? `${content.headline.text} ${content.headline.accent}`]
  for (const block of [top[2], ...content.blocks]) {
    if (!block.text) continue
    parts.push((block.tight ? "\n" : "\n\n") + block.text)
  }
  const text = parts.join("") + "\n\n---\n" + foot.text

  return { subject: content.subject, html, text }
}
