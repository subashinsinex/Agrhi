import { ArrowDown, ArrowUpRight, Leaf, Mail, ShieldCheck } from "lucide-react";
import { NavLink, useOutletContext } from "react-router-dom";
import { DELETE_ACCOUNT_PATH, PRIVACY_PATH, SUPPORT_URL } from "../../data/publicPages";
import "./accountPage.css";

export function AccountNavigation() {
  const { copy } = useOutletContext();

  return (
    <nav className="account-page-nav notranslate" translate="no" aria-label={copy.footer.privacy}>
      <ul className="home-shell">
        <li><NavLink to={PRIVACY_PATH} end>{copy.footer.privacy}</NavLink></li>
        <li><NavLink to={DELETE_ACCOUNT_PATH} end>{copy.footer.deleteAccount}</NavLink></li>
      </ul>
    </nav>
  );
}

export function AccountIntro({ label, title, description, note, highlightTitle, highlightText, titleClassName, jumpTo, jumpLabel }) {
  return (
    <header className="account-page-intro">
      <div className="home-shell account-page-intro-grid">
        <div>
          <p className="home-kicker"><Leaf aria-hidden="true" />{label}</p>
          <h1 className={titleClassName}>{title}</h1>
          <p className="home-lede">{description}</p>
          {note && <p className="account-page-note">{note}</p>}
          <a className="home-button account-page-jump" href={jumpTo}>{jumpLabel}<ArrowDown aria-hidden="true" /></a>
        </div>
        <div className="account-page-highlight">
          <ShieldCheck aria-hidden="true" />
          <h2>{highlightTitle}</h2>
          <p>{highlightText}</p>
        </div>
      </div>
    </header>
  );
}

export function AccountSupport({ title, description }) {
  return (
    <div className="account-page-support">
      <div className="account-page-heading">
        <Mail aria-hidden="true" />
        <div><h2>{title}</h2><p>{description}</p></div>
      </div>
      <a className="home-button home-button--secondary" href={SUPPORT_URL}>
        support@farmlead.in<ArrowUpRight aria-hidden="true" />
      </a>
    </div>
  );
}
