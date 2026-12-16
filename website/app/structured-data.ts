import { origin, supportEmail } from "./site"

// Plain one-line description, repeated in the footer, llms.txt and future
// profiles so search engines and AI assistants recognize one Repvel.
export const tagline = "Repvel is an Apple Watch app that estimates rep speed for velocity-based training."

// schema.org data for the homepage. No ratings or offers: there are no public
// reviews yet and the app can't be downloaded, so neither can be stated.
const graph = {
  "@context": "https://schema.org",
  "@graph": [
    {
      "@type": "Organization",
      "@id": origin + "/#organization",
      name: "Repvel",
      url: origin + "/",
      logo: origin + "/favicon.svg",
      email: supportEmail,
      contactPoint: { "@type": "ContactPoint", contactType: "customer support", email: supportEmail },
    },
    {
      "@type": "WebSite",
      "@id": origin + "/#website",
      name: "Repvel",
      url: origin + "/",
      publisher: { "@id": origin + "/#organization" },
    },
    {
      "@type": "MobileApplication",
      "@id": origin + "/#app",
      name: "Repvel",
      url: origin + "/",
      description: "Repvel estimates each rep’s speed from Apple Watch motion sensors, taps your wrist when your bench press slows to a speed loss target you choose, and compares sets at the same weight on iPhone. In development; join the beta waitlist.",
      operatingSystem: "watchOS 26 or later, iOS 26 or later",
      applicationCategory: "HealthApplication",
      applicationSubCategory: "Velocity-based training",
      image: origin + "/assets/repvel-social.png",
      featureList: [
        "Rep speed estimated from Apple Watch motion sensors",
        "Wrist tap at a chosen speed loss on bench press and squat",
        "First-rep speed compared at the same weight on iPhone",
        "Set corrections for missed, failed or spotted reps",
        "Shareable set images",
      ],
      publisher: { "@id": origin + "/#organization" },
    },
  ],
}

// Escaping "<" keeps the JSON from ever closing the script tag early.
export const structuredData = JSON.stringify(graph).replace(/</g, "\\u003c")
