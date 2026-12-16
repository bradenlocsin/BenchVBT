import type { Metadata } from "next"

export const origin = "https://repvel.app"
export const supportEmail = "support@repvel.app"
export const privacyEmail = "privacy@repvel.app"

export function pageMetadata(path: string, title: string, description: string): Metadata {
  const url = origin + path
  const preview = {
    url: origin + "/assets/repvel-social.png",
    width: 1200, height: 630, alt: "Repvel rep speed on Apple Watch",
  }
  return {
    title, description,
    alternates: { canonical: url },
    openGraph: { type: "website", url, title, description, siteName: "Repvel", images: [preview] },
    twitter: { card: "summary_large_image", title, description, images: [preview.url] },
  }
}
