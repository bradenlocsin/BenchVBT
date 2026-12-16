import { tagline } from "./structured-data"

// Vinext's client navigation fails in this production bundle. Full page
// navigation also keeps section links usable before React has hydrated.
export function SiteLink(props: React.ComponentPropsWithoutRef<"a">) {
  return <a {...props} />
}

export function Mark() {
  return (
    <svg viewBox="0 0 108 90" width="36" height="30" fill="#2ee0ad" aria-hidden="true">
      <g transform="matrix(1 0 -.18 1 16.2 0)">
        <rect x="1" y="44" width="25" height="46" rx="12.5" />
        <rect x="34" y="22" width="25" height="68" rx="12.5" />
        <rect x="67" width="25" height="90" rx="12.5" fill="#57c4ff"/>
      </g>
    </svg>
  )
}

export function Brand() {
  return <SiteLink className="brand" href="/#overview" aria-label="Repvel home"><Mark />Repvel</SiteLink>
}

export function Footer() {
  return (
    <footer className="wrap footer">
      <Brand />
      <span>{tagline} © 2026 Repvel</span>
      <nav aria-label="Footer">
        <SiteLink href="/privacy">Privacy</SiteLink>
        <SiteLink href="/support">Support</SiteLink>
      </nav>
      <a href="#top">Back to top ↑</a>
    </footer>
  )
}
