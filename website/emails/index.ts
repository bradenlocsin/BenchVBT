// Every Repvel email, by preview name. scripts/email-preview.mjs and
// tests/email.test.mjs render each entry. Add new emails here.
import type { RenderedEmail } from "./layout.ts"
import { welcomeEmail } from "./welcome.ts"

export const emails: Record<string, () => RenderedEmail> = {
  welcome: () => welcomeEmail(),
}
