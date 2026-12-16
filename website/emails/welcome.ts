// Waitlist welcome. Sent once from lib/welcome-email.ts after a new signup.
// Copy: email design spec §5. Every claim comes from the site or the
// previous welcome email; there are no new dates, numbers or names.
import { renderEmail } from "./layout.ts"
import type { RenderedEmail } from "./layout.ts"
import { button, callout, divider, heading, paragraph, signature, steps } from "./components.ts"
import { site } from "./tokens.ts"
import { wrap } from "./text.ts"

const demo = site.origin + "/#demo"

export function welcomeEmail(options: { year?: number } = {}): RenderedEmail {
  return renderEmail({
    subject: "You’re on the Repvel beta waitlist",
    preheader: "We’ll email you when beta spots open. Here’s what you’ll need to join.",
    eyebrow: "Early access",
    headline: { text: "You’re on the", accent: "waitlist." },
    textTitle: "You’re on the Repvel beta waitlist.",
    lead: "Thanks for joining the Repvel beta waitlist. Repvel estimates every rep’s speed on Apple Watch and taps your wrist when your bench press slows to your target.",
    blocks: [
      heading("What happens next"),
      steps([
        {
          title: "Watch your inbox",
          body: "When beta spots open, we’ll email an invitation to this address. It comes separately from this message. Joining the waitlist doesn’t guarantee a spot.",
        },
        {
          title: "Check your devices",
          body: "The beta needs both of these:",
          detail: callout({
            label: "Requirements",
            textLabel: false,
            rows: [
              { key: "Apple Watch", value: "watchOS 26 or later" },
              { key: "Paired iPhone", value: "iOS 26 or later" },
            ],
          }, { gap: 16 }),
        },
      ]),
      paragraph(
        ["While you wait, try the live demo at ", { text: "repvel.app", href: demo }, ". It’s an illustrative bench simulation, and you don’t need to sign up."],
        { gap: 40, text: wrap("While you wait, try the live demo. It’s an illustrative bench simulation, and you don’t need to sign up:") },
      ),
      button({ label: "Try live demo", href: demo }, { text: demo, tight: true }),
      divider(),
      paragraph(
        ["Didn’t sign up, or want off the list? Email ", { text: "privacy@repvel.app", href: "mailto:privacy@repvel.app" }, " from this address and we’ll remove it."],
        { gap: 40 },
      ),
      signature(),
    ],
    footer: {
      reason: [
        "This email was sent from ", { text: "beta@repvel.app", href: "mailto:beta@repvel.app" },
        " because this address was entered on the waitlist at ", { text: "repvel.app", href: site.origin }, ".",
      ],
      year: options.year,
    },
  })
}
