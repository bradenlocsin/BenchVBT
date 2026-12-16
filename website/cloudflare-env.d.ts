declare namespace Cloudflare {
  interface Env {
    REPVEL_RELEASE?: string;
    // Secret ntfy topic URL for owner phone alerts. Unset means no alerts.
    SIGNUP_ALERT_URL?: string;
    DB?: D1Database;
    BUCKET?: R2Bucket;
  }
}
