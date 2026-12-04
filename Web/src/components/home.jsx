import { useEffect, useState } from "react";
import { Navigate, useLocation, useOutletContext } from "react-router-dom";
import {
  ArrowDown, ArrowLeft, ArrowRight, ArrowUpRight, BrainCircuit, ChevronDown,
  CloudSun, Download, FileText, Globe2, Languages, Leaf, Mail, MapPin,
  Pause, Play, ShieldCheck, Store, Tractor, WifiOff,
} from "lucide-react";
import ProjectOverview from "./agrhi/ProjectOverview";
import { APP_URL, SUPPORT_URL, HOME_ASSETS as ASSETS, PROJECT_PAGES } from "../data/publicPages";
import usePageMetadata from "../hooks/usePageMetadata";

const FEATURE_ICONS = [Leaf, Tractor, CloudSun, Store, Languages, WifiOff];
const FEATURE_SCREENS = [1, 4, 0, 5, null, null];
const ABOUT_ICONS = [Tractor, Globe2, ShieldCheck];
const STAT_ICONS = [BrainCircuit, Languages, WifiOff, ShieldCheck];
const SCREEN_DESCRIPTIONS = [
  "Home dashboard with weather and farm tools",
  "Plant Doctor with a photo of a coffee leaf",
  "Coffee leaf disease detection result",
  "AI model library organized by crop",
  "Crop Care Manager with farm metrics",
  "Marketplace product listings",
  "Coffee beans product details",
  "Agricultural subsidy listings",
];
const SCREENS = SCREEN_DESCRIPTIONS.map((description, index) => ({
  src: `${ASSETS}/screen-${index + 1}.webp`,
  description,
}));

function FeatureShowcase({ copy }) {
  const [feature, setFeature] = useState(0);
  const [active, setActive] = useState(1);
  const [failed, setFailed] = useState([]);
  const [playing, setPlaying] = useState(false);
  const screens = SCREENS.filter((screen) => !failed.includes(screen.src));
  const count = screens.length;
  const index = active % Math.max(count, 1);
  const current = screens[index];

  useEffect(() => {
    if (!playing || count < 2) return undefined;
    const timer = window.setInterval(() => {
      if (!document.hidden) setActive((value) => (value + 1) % count);
    }, 3500);
    return () => window.clearInterval(timer);
  }, [playing, count]);

  function move(offset) {
    setPlaying(false);
    setActive((index + offset + count) % count);
  }

  function selectFeature(nextFeature) {
    setFeature(nextFeature);
    setPlaying(false);
    const screenshot = screens.indexOf(SCREENS[FEATURE_SCREENS[nextFeature]]);
    if (screenshot >= 0) setActive(screenshot);
  }

  return (
    <div className="home-feature-showcase">
      <ul className="home-feature-list">
        {copy.features.map(([title, description], item) => {
          const Icon = FEATURE_ICONS[item];
          const selected = feature === item;
          return (
            <li key={title} data-selected={selected}>
              <button type="button" aria-expanded={selected} aria-controls={`home-feature-note-${item}`} onClick={() => selectFeature(selected ? null : item)}>
                <Icon aria-hidden="true" />
                <span>{title}</span>
                <ChevronDown aria-hidden="true" />
              </button>
              <div className="home-feature-note" id={`home-feature-note-${item}`} hidden={!selected}>
                <p>{description}</p>
                {screens.includes(SCREENS[FEATURE_SCREENS[item]]) && (
                  <a href="#app-preview">{copy.preview.label}<ArrowDown aria-hidden="true" /></a>
                )}
              </div>
            </li>
          );
        })}
      </ul>
      <figure className="home-preview" id="app-preview" tabIndex={-1} aria-label={copy.preview.label}>
        <div className="home-preview-field">
          {current && (
            <div className="home-phone">
              <img
                key={current.src}
                src={current.src}
                width="560"
                height="1233"
                loading="lazy"
                alt={current.description}
                lang="en"
                onError={() => setFailed((previous) => [...previous, current.src])}
              />
            </div>
          )}
        </div>
        <figcaption className="home-preview-bar">
          <span className="home-preview-caption">
            {current ? copy.preview.label : copy.unavailable}
          </span>
          {count > 1 && (
            <div className="home-preview-controls">
              <button type="button" aria-label={copy.previous} onClick={() => move(-1)}>
                <ArrowLeft aria-hidden="true" />
              </button>
              <span className="home-preview-count" aria-live={playing ? "off" : "polite"}>
                <span className="home-sr-only">{copy.preview.screenshot} </span>
                {index + 1} / {count}
              </span>
              <button type="button" aria-label={copy.next} onClick={() => move(1)}>
                <ArrowRight aria-hidden="true" />
              </button>
              <button type="button" aria-label={playing ? copy.pause : copy.play} onClick={() => setPlaying(!playing)}>
                {playing ? <Pause aria-hidden="true" /> : <Play aria-hidden="true" />}
              </button>
            </div>
          )}
        </figcaption>
      </figure>
    </div>
  );
}

function SectionHeading({ id, copy }) {
  return (
    <div className="home-section-heading">
      <p className="home-kicker">{copy.kicker}</p>
      <h2 id={id}>{copy.title}</h2>
      <p className="home-lede">{copy.description}</p>
    </div>
  );
}

export default function Home() {
  const { copy, language, reloadDocument } = useOutletContext();
  const { hash, search } = useLocation();
  const legacyPage = PROJECT_PAGES.find((page) => page.legacyHash === hash);

  usePageMetadata({
    title: "AGRHI Farm Management — Smart Agriculture & Erasmus+ Innovation",
    description: "Explore the AGRHI Farm Management Application, smart agriculture, agricultural education, innovation hubs and Erasmus+ collaboration.",
    path: "/",
  });

  if (legacyPage) return <Navigate to={legacyPage.path + search} replace />;

  return (
    <>
    <section className="home-hero notranslate" id="home" tabIndex={-1} translate="no">
      <picture className="home-hero-image">
        <source media="(max-width: 640px)" srcSet={`${ASSETS}/farmer-field-mobile.webp`} />
        <img
          src={`${ASSETS}/farmer-field-1536.webp`}
          srcSet={`${ASSETS}/farmer-field-1080.webp 1080w, ${ASSETS}/farmer-field-1536.webp 1536w`}
          sizes="100vw"
          width="1536"
          height="1024"
          alt=""
          fetchPriority="high"
        />
      </picture>
      <div className="home-shell home-hero-inner">
        <div className="home-hero-copy">
          <p className="home-kicker"><Leaf aria-hidden="true" />{copy.hero.eyebrow}</p>
          <h1>{language === "en" ? <>Your smart{" "}<br /><em>farm assistant.</em></> : copy.hero.title}</h1>
          <p className="home-lede">{copy.hero.description}</p>
          <div className="home-hero-actions">
            <a className="home-button home-button--primary" href={APP_URL} target="_blank" rel="noreferrer">
              <Download aria-hidden="true" />
              <span>{copy.hero.app}<small>Android</small></span>
              <ArrowUpRight aria-hidden="true" />
            </a>
            <a className="home-button home-button--secondary" href="/user_manual.pptx" target="_blank" rel="noreferrer">
              <FileText aria-hidden="true" />{copy.hero.manual}
            </a>
          </div>
        </div>
        <a className="home-explore" href="#features"><ArrowDown aria-hidden="true" />{copy.hero.explore}</a>
      </div>
    </section>

    <div className="home-proof notranslate" translate="no">
      <ul className="home-shell home-proof-list">
        {copy.stats.map(([value, label], index) => {
          const Icon = STAT_ICONS[index];
          return <li key={label}><Icon aria-hidden="true" /><div><strong>{value}</strong><span>{label}</span></div></li>;
        })}
      </ul>
    </div>

    <section className="home-section home-shell notranslate" id="features" tabIndex={-1} aria-labelledby="home-features-title" translate="no">
      <SectionHeading id="home-features-title" copy={copy.featureSection} />
      <FeatureShowcase copy={copy} />
    </section>

    <section className="home-about notranslate" id="about" tabIndex={-1} aria-labelledby="home-about-title" translate="no">
      <img
        className="home-about-image"
        src={`${ASSETS}/fields-640.webp`}
        srcSet={`${ASSETS}/fields-640.webp 640w, ${ASSETS}/fields-1280.webp 1280w`}
        sizes="100vw"
        width="640"
        height="242"
        loading="lazy"
        alt=""
      />
      <div className="home-shell home-section home-about-grid">
        <SectionHeading id="home-about-title" copy={copy.about} />
        <ul className="home-about-list">
          {copy.about.points.map(([title, description], index) => {
            const Icon = ABOUT_ICONS[index];
            return (
              <li key={title}>
                <Icon aria-hidden="true" />
                <div><h3>{title}</h3><p>{description}</p></div>
              </li>
            );
          })}
        </ul>
      </div>
    </section>

    <ProjectOverview copy={copy} reloadDocument={reloadDocument} />

    <section className="home-shell home-section home-contact notranslate" id="contact" tabIndex={-1} aria-labelledby="home-contact-title" translate="no">
      <div className="home-section-heading">
        <p className="home-kicker">{copy.contact.kicker}</p>
        <h2 id="home-contact-title">{copy.contact.title}</h2>
        <p className="home-lede">{copy.contact.description}</p>
      </div>
      <address>
        <a className="home-button home-button--primary" href={SUPPORT_URL}><Mail aria-hidden="true" />support@farmlead.in</a>
        <p><MapPin aria-hidden="true" />{copy.contact.location}</p>
      </address>
    </section>
    </>
  );
}
