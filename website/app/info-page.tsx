import { Brand, Footer, SiteLink } from "./identity"

type Section = { label: string; id: string; content: React.ReactNode }

export function InfoPage({ title, accent, introduction, sections }: {
  title: string
  accent: string
  introduction: string
  sections: Section[]
}) {
  return (
    <div id="top">
      <a className="skip" href="#main">Skip navigation</a>
      <header className="masthead">
        <div className="wrap head-inner">
          <Brand />
          <SiteLink className="button head-cta" href="/#waitlist">Join waitlist</SiteLink>
        </div>
      </header>
      <main id="main" className="info">
        <div className="wrap">
          <div className="info-heading">
            <p className="eyebrow"><span className="signal"/>Repvel beta</p>
            <h1>{title} <em>{accent}</em></h1>
            <p className="description">{introduction}</p>
          </div>
          <div className="info-layout">
            <nav aria-label="On this page">
              {sections.map(({ label, id }) => <a key={id} href={"#" + id}>{label}</a>)}
            </nav>
            <article>
              {sections.map(({ label, id, content }) => (
                <section key={id} id={id} aria-labelledby={id + "-heading"}>
                  <h2 id={id + "-heading"}>{label}</h2>
                  {content}
                </section>
              ))}
            </article>
          </div>
        </div>
      </main>
      <Footer />
    </div>
  )
}
