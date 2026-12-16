import { SiteLink } from "../identity"
import { InfoPage } from "../info-page"
import { pageMetadata, privacyEmail, supportEmail } from "../site"

export const metadata = pageMetadata("/support", "Repvel Support", "Get help with beta access, Apple Watch setup, recorded sets and waitlist requests.")

export default function Support() {
  return <InfoPage title="Repvel" accent="support" introduction="Get help with the beta, your Watch or a set that didn’t look right." sections={[
    {
      id: "contact", label: "Contact Repvel", content: <>
        <p>Email <a href={`mailto:${supportEmail}`}>{supportEmail}</a>. If something went wrong, tell us what you tapped, what you expected and what happened. Include your Watch and iPhone models, software versions and Repvel build if available.</p>
        <p>Please leave out health information, workout files, passwords and verification codes.</p>
      </>,
    },
    {
      id: "beta", label: "Beta access", content: <>
        <p>Repvel is in development. <SiteLink href="/#waitlist">Join the waitlist</SiteLink> to get an email invitation when beta spots open. Joining the waitlist doesn’t install the app or guarantee a spot.</p>
        <p>You’ll need an Apple Watch running watchOS 26 or later and a paired iPhone running iOS 26 or later. When invited, open the invitation on your iPhone and follow <a href="https://testflight.apple.com/">Apple’s TestFlight instructions</a>.</p>
      </>,
    },
    {
      id: "sets", label: "Recording a set", content: <>
        <p>Choose bench press on your Watch, enter your weight for the lift and start the set. Keep your watch position and grip consistent when comparing sessions. Repvel estimates wrist speed, which can differ from bar speed.</p>
        <p>A short tap counts a rep. A stronger pattern signals your speed loss target. The cue can’t tell you whether another rep is safe.</p>
      </>,
    },
    {
      id: "corrections", label: "Missing or extra reps", content: <>
        <p>Open the saved set on your iPhone or Watch and correct the rep count. Mark missed, failed, spotted or extra reps as appropriate. A manually added rep has no measured speed.</p>
        <p>If the set hasn’t appeared on your iPhone, open Repvel on both paired devices and allow time for them to sync. Keep the original set on your Watch while you wait.</p>
      </>,
    },
    {
      id: "data", label: "Waitlist and data requests", content: <p>To leave the waitlist, <a href={`mailto:${privacyEmail}?subject=Remove%20me%20from%20the%20waitlist`}>request removal</a> from the address you used to sign up. The <SiteLink href="/privacy#removal">privacy policy</SiteLink> explains how to remove training data from your devices.</p>,
    },
  ]}/>
}
