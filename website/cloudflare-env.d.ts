declare namespace Cloudflare {
  interface Env {
    REPVEL_RELEASE?: string;
    // Secret ntfy topic URL for owner phone alerts. Unset means no alerts.
    SIGNUP_ALERT_URL?: string;
    // Turnstile secret. Unset turns the bot check and welcome email off.
    TURNSTILE_SECRET?: string;
    // Resend API key for the welcome email. Unset means no email.
    RESEND_API_KEY?: string;
    // Local checks only: fake service endpoints.
    TURNSTILE_VERIFY_URL?: string;
    RESEND_API_URL?: string;
    // Per-IP signup limit. Absent in builds without the binding.
    SIGNUP_LIMIT?: RateLimit;
    DB?: D1Database;
    BUCKET?: R2Bucket;
  }
}
