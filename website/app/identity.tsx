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
  return <a className="brand" href="#overview" aria-label="Repvel home"><Mark />Repvel</a>
}
