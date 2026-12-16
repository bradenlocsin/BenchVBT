// Response headers added by the Worker to every page and API response.
// Static files under /_next/static and /assets are served by Cloudflare
// without running the Worker, so they don't receive these.

const turnstile = "https://challenges.cloudflare.com";

// Enforced: rules that can't break scripts, styles or the WebGL demo.
const enforced = [
  "frame-ancestors 'none'",
  "base-uri 'self'",
  "object-src 'none'",
  "form-action 'self'",
].join("; ");

// Report-only: the full policy. Browsers log violations to the console and
// block nothing. Enforce it once real visits show no violations. React's
// streamed page data uses inline scripts, so 'unsafe-inline' is required.
const reportOnly = [
  "default-src 'self'",
  `script-src 'self' 'unsafe-inline' ${turnstile}`,
  "style-src 'self' 'unsafe-inline'",
  "img-src 'self' data: blob:",
  "font-src 'self'",
  `connect-src 'self' ${turnstile}`,
  `frame-src ${turnstile}`,
  "worker-src 'self' blob:",
  enforced,
].join("; ");

export const securityHeaders = {
  // No includeSubDomains or preload yet: both are hard to undo.
  "Strict-Transport-Security": "max-age=31536000",
  "Content-Security-Policy": enforced,
  "Content-Security-Policy-Report-Only": reportOnly,
  "X-Content-Type-Options": "nosniff",
  "X-Frame-Options": "DENY",
  "Referrer-Policy": "strict-origin-when-cross-origin",
  "Permissions-Policy": "camera=(), microphone=(), geolocation=(), payment=(), usb=()",
};

export function addSecurityHeaders(headers) {
  for (const [name, value] of Object.entries(securityHeaders)) headers.set(name, value);
}
