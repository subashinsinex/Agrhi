import { useEffect, useRef, useState } from "react";
import { Link, matchPath, Outlet, useLocation, useNavigationType } from "react-router-dom";
import { ArrowUpRight, ChevronDown, Globe2, Menu, X } from "lucide-react";
import { TRANSLATIONS } from "../../data/homepageCopy";
import { DELETE_ACCOUNT_PATH, HOME_ASSETS, PRIVACY_PATH, PROJECT_PAGES, SUPPORT_URL } from "../../data/publicPages";
import "../home.css";

const LANGUAGE_KEY = "agrhi-website-language";
const LANGUAGES = [
  ["en", "English"], ["ta", "தமிழ்"], ["hi", "हिन्दी"], ["te", "తెలుగు"],
];
const NAV_SECTIONS = ["home", "features", "about", "agrhi-project", "contact"];

function getLanguage() {
  try {
    const saved = localStorage.getItem(LANGUAGE_KEY);
    return LANGUAGES.some(([code]) => code === saved) ? saved : "en";
  } catch {
    return "en";
  }
}

function Brand({ reloadDocument }) {
  return (
    <Link className="home-brand" to="/" reloadDocument={reloadDocument}>
      <img src={`${HOME_ASSETS}/mark.webp`} width="40" height="40" alt="" />
      <span>AGRHI</span>
    </Link>
  );
}

function SiteHeader({ copy, language, isHome, isProject, onLanguageChange }) {
  const [menuOpen, setMenuOpen] = useState(false);
  const [active, setActive] = useState("home");
  const toggle = useRef(null);
  const reloadDocument = language !== "en";
  const navLabels = { ...copy.nav, "agrhi-project": copy.project };

  useEffect(() => {
    if (!isHome) return undefined;
    const sections = NAV_SECTIONS.map((id) => document.getElementById(id)).reverse();
    const updateActive = () => {
      const offset = Math.max(110, window.innerHeight * 0.28);
      const current = sections.find((section) => section?.getBoundingClientRect().top <= offset);
      const atBottom = window.scrollY + window.innerHeight >= document.documentElement.scrollHeight - 1;
      setActive(atBottom ? "contact" : current?.id ?? "home");
    };
    updateActive();
    window.addEventListener("scroll", updateActive, { passive: true });
    window.addEventListener("resize", updateActive);
    return () => {
      window.removeEventListener("scroll", updateActive);
      window.removeEventListener("resize", updateActive);
    };
  }, [isHome]);

  function dismissOnEscape(event) {
    if (event.key !== "Escape" || !menuOpen) return;
    setMenuOpen(false);
    toggle.current?.focus();
  }

  return (
    <header className="home-header notranslate" translate="no" onKeyDown={dismissOnEscape}>
      <a className="home-skip" href="#home-content">{copy.skip}</a>
      <div className="home-shell home-header-inner">
        <Brand reloadDocument={reloadDocument} />
        <div className="home-header-actions">
          <label className="home-language">
            <Globe2 aria-hidden="true" />
            <select value={language} aria-label={copy.language} onChange={(event) => onLanguageChange(event.target.value)}>
              {LANGUAGES.map(([code, label]) => <option key={code} value={code} lang={code}>{label}</option>)}
            </select>
            <ChevronDown aria-hidden="true" />
          </label>
          <Link className="home-admin" to="/login" reloadDocument={reloadDocument}>{copy.adminPortal}<ArrowUpRight aria-hidden="true" /></Link>
          <button
            className="home-menu-toggle"
            type="button"
            ref={toggle}
            aria-label={copy.toggleNavigation}
            aria-controls="home-navigation"
            aria-expanded={menuOpen}
            onClick={() => setMenuOpen(!menuOpen)}
          >
            {menuOpen ? <X aria-hidden="true" /> : <Menu aria-hidden="true" />}
          </button>
        </div>
        <nav id="home-navigation" className="home-nav" data-open={menuOpen} aria-label={copy.navigation}>
          {NAV_SECTIONS.map((id) => (
            <Link
              key={id}
              to={id === "agrhi-project" ? "/project" : id === "home" ? "/" : `/#${id}`}
              reloadDocument={reloadDocument && (id === "agrhi-project" || !isHome)}
              aria-current={(isHome ? active === id : isProject && id === "agrhi-project") ? "location" : undefined}
              onClick={() => setMenuOpen(false)}
            >
              {navLabels[id]}
            </Link>
          ))}
          <Link className="home-mobile-admin" to="/login" reloadDocument={reloadDocument}>{copy.adminPortal}<ArrowUpRight aria-hidden="true" /></Link>
        </nav>
      </div>
    </header>
  );
}

export default function PublicSite() {
  const [language, setLanguage] = useState(getLanguage);
  const copy = TRANSLATIONS[language];
  const { pathname, hash, key } = useLocation();
  const navigationType = useNavigationType();
  const isHome = pathname === "/";
  const isProject = PROJECT_PAGES.some(({ path }) => matchPath(path, pathname));
  const usesTranslationWidget = isHome || isProject;
  const reloadDocument = language !== "en";
  const content = useRef(null);

  useEffect(() => {
    const previousLanguage = document.documentElement.lang;
    document.documentElement.lang = language;
    return () => { document.documentElement.lang = previousLanguage; };
  }, [language]);

  useEffect(() => {
    if (!usesTranslationWidget || language === "en") return undefined;

    const callback = "agrhiGoogleTranslateReady";
    function initialize() {
      const TranslateElement = window.google?.translate?.TranslateElement;
      if (!TranslateElement || !document.getElementById("agrhi-google-translate")) return;
      new TranslateElement(
        { pageLanguage: "en", includedLanguages: "ta,hi,te", autoDisplay: false },
        "agrhi-google-translate",
      );
    }

    if (window.google?.translate?.TranslateElement) {
      initialize();
      return undefined;
    }

    window[callback] = initialize;
    const script = document.createElement("script");
    script.src = `https://translate.google.com/translate_a/element.js?cb=${callback}`;
    script.async = true;
    document.head.appendChild(script);

    return () => {
      script.remove();
      delete window[callback];
    };
  }, [language, usesTranslationWidget]);

  useEffect(() => {
    const syncLanguage = () => setLanguage(getLanguage());
    const events = ["pageshow", "popstate", "storage"];
    events.forEach((event) => window.addEventListener(event, syncLanguage));
    return () => events.forEach((event) => window.removeEventListener(event, syncLanguage));
  }, []);

  useEffect(() => {
    const target = hash && document.getElementById(hash.slice(1));
    if (target) {
      target.scrollIntoView();
      if (navigationType !== "POP") target.focus({ preventScroll: true });
    } else if (navigationType !== "POP" || key === "default") {
      window.scrollTo(0, 0);
      if (navigationType !== "POP") content.current?.focus({ preventScroll: true });
    }
  }, [hash, key, navigationType]);

  function changeLanguage(nextLanguage) {
    try {
      localStorage.setItem(LANGUAGE_KEY, nextLanguage);
    } catch {
      setLanguage(nextLanguage);
      return;
    }
    document.cookie = `googtrans=/en/${nextLanguage}; path=/; SameSite=Lax`;
    if (usesTranslationWidget) {
      // Start the widget with the original English markup.
      window.location.reload();
    } else {
      setLanguage(nextLanguage);
    }
  }

  return (
    <div className="agrhi-home" lang={language}>
      <div id="agrhi-google-translate" aria-hidden="true" />
      <SiteHeader key={pathname} copy={copy} language={language} isHome={isHome} isProject={isProject} onLanguageChange={changeLanguage} />
      <main id="home-content" ref={content} tabIndex={-1}>
        <Outlet context={{ copy, language, reloadDocument }} />
      </main>

      <footer className="home-footer notranslate" translate="no">
        <div className="home-shell">
          <div className="home-footer-grid">
            <div className="home-footer-brand">
              <Brand reloadDocument={reloadDocument} />
              <p>{copy.footer.brand}</p>
              <p>{copy.logoTag}</p>
            </div>
            <ul>
              {PROJECT_PAGES.map(({ key, path }) => (
                <li key={path}><Link to={path} reloadDocument={reloadDocument}>{copy[key]}</Link></li>
              ))}
            </ul>
            <ul>
              <li><Link to={PRIVACY_PATH} reloadDocument={reloadDocument && usesTranslationWidget}>{copy.footer.privacy}</Link></li>
              <li><Link to={DELETE_ACCOUNT_PATH} reloadDocument={reloadDocument && usesTranslationWidget}>{copy.footer.deleteAccount}</Link></li>
              <li><a href={SUPPORT_URL}>{copy.footer.support}</a></li>
              <li><Link to="/login" reloadDocument={reloadDocument}>{copy.footer.adminLogin}</Link></li>
            </ul>
          </div>
          <p className="home-footer-bottom">© {new Date().getFullYear()} AGRHI · {copy.footer.programme}</p>
        </div>
      </footer>
    </div>
  );
}
