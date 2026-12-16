// Brand tokens for Repvel email. Hex only: email clients handle rgba() and
// custom properties unreliably, and Gmail drops a <style> block that uses them.
// Source: the email design spec, flattened from website/app/globals.css.

export const color = {
  canvas: "#080d12", // body, wrapper, container and every content cell
  surface: "#0c151d", // callouts
  surfaceBorder: "#24353f",
  hairline: "#222b32", // dividers on the canvas
  hairlineOnSurface: "#25323b", // rows inside a callout
  strong: "#f4f8fb", // headline, titles, values, signature (18.3:1)
  body: "#bac6cf", // paragraphs (11.2:1)
  muted: "#aab8c4", // step bodies, secondary paragraphs (9.6:1)
  fine: "#94a7b3", // footer, mono keys (7.8:1)
  accent: "#5bf0be", // eyebrow, accent phrase, links, numerals (13.6:1)
  buttonBg: "#62efbf",
  buttonBorder: "#95f6d2",
  buttonText: "#041c16", // 12.4:1 on buttonBg
  caution: "#ffb29a", // caution callout label only
  separator: "#5f707b", // decorative middle dot in the footer
} as const

// Used only by @media print, so a printed email is dark-on-white.
export const light = {
  canvas: "#ffffff",
  surface: "#f4f8fb",
  hairline: "#d9e2e8",
  strong: "#080d12",
  body: "#2b3740",
  fine: "#56656f",
  accent: "#08694d",
  caution: "#9a3412",
} as const

export const font = {
  sans: "Geist,-apple-system,BlinkMacSystemFont,'SF Pro Text','Segoe UI',Roboto,'Helvetica Neue',Helvetica,Arial,sans-serif",
  serif: "'Instrument Serif','Iowan Old Style',ui-serif,'New York','Palatino Linotype',Palatino,Georgia,'Times New Roman',serif",
  mono: "'Geist Mono',ui-monospace,SFMono-Regular,Menlo,Consolas,'Liberation Mono',monospace",
} as const

export const site = {
  origin: "https://repvel.app",
  privacy: "https://repvel.app/privacy#website",
  support: "https://repvel.app/support",
  // Never overwrite this file. Publish a new name (…-v2.png) if it must change.
  icon: "https://repvel.app/assets/email/repvel-icon-96.png",
  fonts: {
    sans: "https://repvel.app/assets/geist.woff2",
    serif: "https://repvel.app/assets/serif.woff2",
    mono: "https://repvel.app/assets/mono.woff2",
  },
} as const

// Desktop content measure is 600 - 2 × 40 = 520 px; mobile padding is 24 px.
export const layout = { width: 600, pad: 40, padMobile: 24 } as const

// Plain-text parts wrap at this many characters.
export const TEXT_WIDTH = 68
