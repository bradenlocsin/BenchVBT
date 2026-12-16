import { SiteLink } from "../identity"
import { InfoPage } from "../info-page"
import { pageMetadata, privacyEmail } from "../site"

export const metadata = pageMetadata("/privacy", "Privacy Policy | Repvel", "How Repvel handles training data, Apple Health permissions, beta feedback and waitlist emails, and how to delete your data.")

export default function Privacy() {
  return <InfoPage title="Privacy" accent="policy" introduction="Repvel keeps your training log on your devices. The beta waitlist is separate. Updated December 16, 2026." sections={[
    {
      id: "training", label: "Your training log", content: <>
        <p>Repvel uses Apple Watch motion sensors to count reps and estimate speed. Your sets, corrections and settings stay on your devices. Training data syncs between your paired Watch and iPhone.</p>
        <p>The app works without a Repvel account. Repvel doesn’t send your training log to the developer, sell your personal information or use health data for advertising.</p>
      </>,
    },
    {
      id: "health", label: "Apple Health", content: <>
        <p>With permission, Repvel can read workouts, heart rate and active energy to track training, and save workouts and active energy to Apple Health. On iPhone, you can log body weight and choose whether to read or save it in Health.</p>
        <p>Change or withdraw permissions in Health or your device’s privacy settings. Changing permissions leaves existing records in place.</p>
      </>,
    },
    {
      id: "recordings", label: "Optional recordings", content: <>
        <p>Buffer last set temporarily holds wrist motion. If you keep a trace, Repvel sends it to your paired iPhone. Each device keeps up to five traces. They expire after seven days and are removed the next time Repvel checks them. You can delete them sooner in Settings.</p>
        <p>Record debug dump is a separate option that keeps up to ten calibration folders on your Watch.</p>
      </>,
    },
    {
      id: "sharing", label: "Sharing and TestFlight", content: <>
        <p>A Live Activity can show set details on your Lock Screen. If you export a card, CSV or diagnostic file, the recipient may keep a copy.</p>
        <p>When you test through TestFlight, Apple shares beta usage and crash information with the developer. Apple and the developer can receive feedback and screenshots you submit. Leave out health details. See <a href="https://testflight.apple.com/#privacy-data">Apple’s TestFlight privacy information</a>.</p>
      </>,
    },
    {
      id: "website", label: "Website and waitlist", content: <>
        <p>The demo uses sample data. Your browser saves your motion preference on this device. Clear site data in your browser to reset it.</p>
        <p>If you join the waitlist, we store your email address and signup time to manage invitations and contact you about the Repvel beta. We also store how you found the site, as a short label: the domain of the site you came from, such as reddit.com, or the name in a tagged link, such as tiktok. We don’t store the address of the page you came from. We keep the entry until you request removal or the beta ends, whichever comes first.</p>
        <p>We use ChatGPT Sites and Cloudflare to serve the website and run the waitlist. They process website requests, including network and browser information. Cloudflare Turnstile checks that a waitlist signup comes from a person. Resend sends the waitlist confirmation email, so it processes your address and that message. Zoho Mail processes your address and messages when you email us. We keep support messages for as long as needed to resolve your request.</p>
      </>,
    },
    {
      id: "removal", label: "Removing your data", content: <>
        <p>Repvel keeps your training log until you remove it. On iPhone, open Repvel and choose <strong>Settings → Delete all data</strong> to clear sets, body weight entries and kept traces. Changes can take time to reach your Watch.</p>
        <p>Manage Health records in Apple Health. To remove local debug dumps, delete the Watch app and its data. Delete any exported copies separately.</p>
        <p>For privacy questions or to access, correct or delete your waitlist entry or support messages, email <a href={`mailto:${privacyEmail}`}>{privacyEmail}</a> from the address you used. You can also <SiteLink href="/support">get help with Repvel</SiteLink>.</p>
      </>,
    },
  ]}/>
}
