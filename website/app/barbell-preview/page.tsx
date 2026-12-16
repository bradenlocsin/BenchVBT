import type { Metadata } from "next"
import { notFound } from "next/navigation"
import { Preview } from "./preview"

// Development preview for tuning the barbell renderer. Production builds
// answer 404; the Live Demo is the public home of the renderer.
export const metadata: Metadata = {
  title: "Barbell preview",
  robots: { index: false, follow: false },
}

export default function BarbellPreview() {
  if (process.env.NODE_ENV === "production") notFound()
  return <Preview />
}
