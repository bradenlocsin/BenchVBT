import type { Metadata } from "next"
import "./globals.css"
import { pageMetadata } from "./site"

export const metadata: Metadata = {
  ...pageMetadata("/", "Repvel — Rep speed on Apple Watch",
    "Estimate bench press rep speed with Apple Watch. Feel a tap when you slow down, compare sets on iPhone and try an illustrative bench simulation."),
  icons: { icon: "/favicon.svg" },
}

export default function RootLayout({ children }: Readonly<{ children: React.ReactNode }>) {
  return (
    <html lang="en">
      <head>
        <meta name="theme-color" content="#080d12" />
        <link rel="preload" href="/assets/geist.woff2" as="font" type="font/woff2" crossOrigin="anonymous" />
        <link rel="preload" href="/assets/serif.woff2" as="font" type="font/woff2" crossOrigin="anonymous" />
      </head>
      <body>{children}</body>
    </html>
  )
}
