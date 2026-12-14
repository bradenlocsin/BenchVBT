import type { Metadata } from "next"
import "./globals.css"

const title = "Repvel — Rep speed on Apple Watch"
const description = "Track your bench press on Apple Watch. Feel when your reps slow down, compare sets on iPhone and share a set report."

const origin = "https://repvel.tropic45.chatgpt.site"
const preview = { url: origin + "/assets/repvel-social.png", width: 1200, height: 630, alt: "Repvel rep speed on Apple Watch" }

export const metadata: Metadata = {
  title, description,
  icons: { icon: "/favicon.svg" },
  openGraph: { type: "website", title, description, siteName: "Repvel", images: [preview] },
  twitter: { card: "summary_large_image", title, description, images: [preview.url] },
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
