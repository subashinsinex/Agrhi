import { useState } from "react";
import { ArrowRight, CalendarDays, Check, ExternalLink, Leaf, MapPin, ShieldCheck } from "lucide-react";
import { Link, NavLink, useOutletContext } from "react-router-dom";
import { appComponents, events, officialLinks, partners, pillars, projectFacts, technologies } from "../../data/projectData";
import { pageContent } from "../../data/pageContent";
import { APP_URL, HOME_ASSETS, PROJECT_PAGES } from "../../data/publicPages";
import usePageMetadata from "../../hooks/usePageMetadata";
import "./integratedAgrhiStory.css";

const flow = ["Research", "Education", "Technology", "Demonstration", "Farmer knowledge", "Field feedback"];

function Heading({ id, label, title, intro }) {
  return (
    <div className="home-section-heading story-heading">
      <p className="home-kicker">{label}</p>
      <h2 id={id}>{title}</h2>
      {intro && <p className="home-lede">{intro}</p>}
    </div>
  );
}

function Narrative({ section }) {
  const [selected, setSelected] = useState(null);
  return (
    <div className="story-narrative">
      <div>
        <p className="home-kicker">{section.label}</p>
        <h2>{section.title}</h2>
        {section.paragraphs.map((paragraph) => <p className="story-body" key={paragraph}>{paragraph}</p>)}
      </div>
      <ul className="story-points">
        {section.cards.map((item) => (
          <li key={item}>
            <button type="button" aria-pressed={selected === item} onClick={() => setSelected(selected === item ? null : item)}>
              <span>{item}</span><Check aria-hidden="true" />
            </button>
          </li>
        ))}
      </ul>
    </div>
  );
}

function Topics({ items }) {
  return (
    <ul className="story-topics">
      {items.map(([title, text]) => (
        <li key={title}><h3>{title}</h3><p className="story-body">{text}</p></li>
      ))}
    </ul>
  );
}

function EventTimeline({ year, items }) {
  return (
    <section className="story-event-year" id={year} tabIndex={-1} aria-labelledby={`events-${year}`}>
      <h2 id={`events-${year}`}>{year}</h2>
      <ol className="story-events">
        {items.map((event) => (
          <li key={`${event.title}-${event.date}`}>
            <div className="story-date">
              <span><CalendarDays aria-hidden="true" />{event.date}</span>
            </div>
            <div>
              <div className="story-event-meta">
                <span>{event.type}</span>
                <span><MapPin aria-hidden="true" />{event.place}</span>
              </div>
              <h3>{event.title}</h3>
              <p className="story-body">{event.text}</p>
              {event.url && <a className="story-link" href={event.url} target="_blank" rel="noreferrer">View official event record <ExternalLink aria-hidden="true" /></a>}
            </div>
          </li>
        ))}
      </ol>
    </section>
  );
}

const calendar = {
  eyebrow: "Knowledge exchange",
  title: "Training, workshops and conferences",
  intro: "A verified chronology of AGRHI events, with dates and venues drawn from the official project record.",
};

const contentByPage = {
  project: pageContent.project,
  smartAgriculture: pageContent.smart,
  innovation: pageContent.innovation,
  erasmus: pageContent.erasmus,
  events: calendar,
};

const eventYears = [...new Set(events.map(({ year }) => year))];

function ProjectFacts() {
  return (
    <dl className="story-facts">
      {projectFacts.map(([name, value]) => <div key={name}><dt>{name}</dt><dd>{value}</dd></div>)}
    </dl>
  );
}

function ProjectContent() {
  const [definition, context, ...impact] = pageContent.project.sections;
  return (
    <>
      <div className="home-shell story-reading">
        <Narrative section={definition} />
        <Narrative section={context} />
      </div>
      <section className="story-flow" aria-labelledby="story-flow-title">
        <div className="home-shell story-reading">
          <Heading id="story-flow-title" label="Classrooms to farms" title="Knowledge improves when it moves in both directions" />
          <ol>
            {flow.map((step, index) => <li key={step}><span>{step}</span>{index < flow.length - 1 && <ArrowRight aria-hidden="true" />}</li>)}
          </ol>
        </div>
      </section>
      <section className="home-shell story-reading story-chapter" aria-labelledby="story-foundations-title">
        <Heading id="story-foundations-title" label="Project foundations" title="Six connected pillars for agricultural capacity building" />
        <Topics items={pillars.map(([, title, text]) => [title, text])} />
        {impact.map((section) => <Narrative key={section.title} section={section} />)}
      </section>
    </>
  );
}

function SmartContent() {
  const [definition, offline, health, ...practice] = pageContent.smart.sections;
  return (
    <>
      <div className="home-shell story-reading">
        <Narrative section={definition} />
        <Narrative section={offline} />
      </div>
      <section className="story-tint" aria-labelledby="story-architecture-title">
        <div className="home-shell story-reading story-chapter">
          <Heading id="story-architecture-title" label="Platform architecture" title="The AGRHI digital ecosystem" />
          <Topics items={appComponents} />
        </div>
      </section>
      <div className="home-shell story-reading">
        <Narrative section={health} />
        <aside className="story-warning">
          <ShieldCheck aria-hidden="true" />
          <div>
            <h3>Responsible decision support</h3>
            <p>AGRHI’s AI output is guidance, not a substitute for professional agricultural advice. Image quality, crop variety and conditions outside training data can affect a result, so predictions should be verified with a local expert before action.</p>
          </div>
        </aside>
        {practice.map((section) => <Narrative key={section.title} section={section} />)}
      </div>
    </>
  );
}

function InnovationContent() {
  const [hubs, ...learning] = pageContent.innovation.sections;
  return (
    <>
      <div className="home-shell story-reading"><Narrative section={hubs} /></div>
      <section className="story-tint" aria-labelledby="story-technologies-title">
        <div className="home-shell story-reading story-chapter">
          <Heading id="story-technologies-title" label="Technology in action" title="Tools become meaningful through practical learning" />
          <Topics items={technologies} />
        </div>
      </section>
      <div className="home-shell story-reading">
        {learning.map((section) => <Narrative key={section.title} section={section} />)}
      </div>
    </>
  );
}

function ErasmusContent() {
  return (
    <>
      <section className="story-tint" aria-labelledby="story-consortium-title">
        <div className="home-shell story-reading story-chapter">
          <Heading id="story-consortium-title" label="AGRHI consortium" title="Eleven partners across six countries" />
          <ul className="story-topics story-partners">
            {partners.map(({ country, institutions }) => (
              <li key={country}><h3>{country}</h3><ul>{institutions.map((name) => <li key={name}>{name}</li>)}</ul></li>
            ))}
          </ul>
        </div>
      </section>
      <div className="home-shell story-reading">
        {pageContent.erasmus.sections.map((section) => <Narrative key={section.title} section={section} />)}
      </div>
    </>
  );
}

function EventsContent() {
  return (
    <div className="home-shell story-reading story-chapter">
      {eventYears.map((year) => <EventTimeline key={year} year={year} items={events.filter((event) => event.year === year)} />)}
    </div>
  );
}

const pageBodies = {
  project: ProjectContent,
  smartAgriculture: SmartContent,
  innovation: InnovationContent,
  erasmus: ErasmusContent,
  events: EventsContent,
};

function PageAction({ pageKey, copy, reloadDocument }) {
  if (pageKey === "smartAgriculture") {
    return <a className="home-button home-button--primary" href={APP_URL} target="_blank" rel="noreferrer">{copy.hero.app}<ExternalLink aria-hidden="true" /></a>;
  }
  if (pageKey === "erasmus") {
    return <a className="home-button home-button--secondary" href={officialLinks.erasmus} target="_blank" rel="noreferrer">Official Erasmus+ project page<ExternalLink aria-hidden="true" /></a>;
  }
  if (pageKey === "innovation") {
    return <Link className="home-button home-button--secondary" to="/events" reloadDocument={reloadDocument}>{copy.events}<ArrowRight aria-hidden="true" /></Link>;
  }
  if (pageKey === "events") {
    return <ul className="story-year-links">{eventYears.map((year) => <li key={year}><a href={`#${year}`}>{year}</a></li>)}</ul>;
  }
  return <a className="home-button home-button--secondary" href={officialLinks.project} target="_blank" rel="noreferrer">Official AGRHI project<ExternalLink aria-hidden="true" /></a>;
}

function PageVisual({ pageKey }) {
  if (pageKey === "project") return <ProjectFacts />;
  if (pageKey === "smartAgriculture") {
    return (
      <figure className="story-visual story-app-visual">
        <img src={`${HOME_ASSETS}/screen-2.webp`} width="560" height="1233" alt="AGRHI Plant Doctor crop health screen" />
        <figcaption>Plant Doctor in the AGRHI app</figcaption>
      </figure>
    );
  }
  if (pageKey === "innovation") {
    return (
      <picture className="story-visual story-field-visual">
        <img src={`${HOME_ASSETS}/fields-1280.webp`} srcSet={`${HOME_ASSETS}/fields-640.webp 640w, ${HOME_ASSETS}/fields-1280.webp 1280w`} sizes="(max-width: 819px) 92vw, 480px" width="1280" height="484" alt="" />
      </picture>
    );
  }
  return null;
}

export default function ProjectPage({ page }) {
  const { copy, reloadDocument } = useOutletContext();
  const { key, path } = page;
  const { title, intro, eyebrow } = contentByPage[key];
  const Body = pageBodies[key];
  const hasVisual = ["project", "smartAgriculture", "innovation"].includes(key);

  usePageMetadata({ title: `${title} | AGRHI`, description: intro, path });

  return (
    <article className="agrhi-story story-page">
      <nav className="story-page-nav notranslate" translate="no" aria-label={copy.project}>
        <ul className="home-shell">
          {PROJECT_PAGES.map((page) => (
            <li key={page.path}><NavLink end reloadDocument={reloadDocument} to={page.path}>{copy[page.key]}</NavLink></li>
          ))}
        </ul>
      </nav>
      <header className={`story-intro story-intro--${key}`}>
        <div className={`home-shell story-page-hero${hasVisual ? " story-intro-grid" : ""}`}>
          <div>
            <p className="home-kicker"><Leaf aria-hidden="true" />{eyebrow}</p>
            <h1>{title}</h1>
            <p className="home-lede">{intro}</p>
            <div className="story-actions"><PageAction pageKey={key} copy={copy} reloadDocument={reloadDocument} /></div>
          </div>
          <PageVisual pageKey={key} />
        </div>
      </header>
      <Body />
      {key === "project" && (
        <section className="story-close" aria-labelledby="story-close-title">
          <div className="home-shell story-reading">
            <Heading id="story-close-title" label="From knowledge to fields" title="Agricultural progress is built through people, skills and useful technology." intro="AGRHI provides a foundation for continuing education, research collaboration, farmer-oriented innovation and responsible digital agriculture." />
            <div className="story-actions">
              <Link className="home-button home-button--primary" to="/smart-agriculture" reloadDocument={reloadDocument}>{copy.smartAgriculture}<ArrowRight aria-hidden="true" /></Link>
              <Link className="home-button home-button--secondary" to="/#contact" reloadDocument={reloadDocument}>{copy.footer.support}</Link>
            </div>
          </div>
        </section>
      )}
    </article>
  );
}
