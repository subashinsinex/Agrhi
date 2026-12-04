import { ArrowRight, CalendarDays, Globe2, Leaf, Sprout, Wrench } from "lucide-react";
import { Link } from "react-router-dom";
import { pageContent } from "../../data/pageContent";
import { PROJECT_PAGES } from "../../data/publicPages";
import "./integratedAgrhiStory.css";

const topics = {
  smartAgriculture: [Sprout, "Field records, offline tools and AI-assisted crop health."],
  innovation: [Wrench, "Hands-on learning, technology demonstrations and applied research."],
  erasmus: [Globe2, "The programme and its eleven partner institutions across six countries."],
  events: [CalendarDays, "Training, workshops and conferences in the project timeline."],
};

export default function ProjectOverview({ copy, reloadDocument }) {
  return (
    <section className="project-overview" id="agrhi-project" tabIndex={-1} aria-labelledby="home-project-title">
      <div className="home-shell home-section">
        <div className="home-section-heading">
          <p className="home-kicker"><Leaf aria-hidden="true" />AGRHI Erasmus+ project</p>
          <h2 id="home-project-title">From agricultural knowledge to practical digital tools</h2>
          <p className="home-lede">{pageContent.project.intro}</p>
          <Link className="home-button home-button--primary" to="/project" reloadDocument={reloadDocument}>
            {copy.project}<ArrowRight aria-hidden="true" />
          </Link>
        </div>
        <ul className="project-overview-links">
          {PROJECT_PAGES.slice(1).map(({ key, path }) => {
            const [Icon, description] = topics[key];
            return (
              <li key={path}>
                <Link to={path} reloadDocument={reloadDocument}>
                  <Icon aria-hidden="true" />
                  <div>
                    <h3 className="notranslate" translate="no">{copy[key]}</h3>
                    <p>{description}</p>
                  </div>
                  <ArrowRight aria-hidden="true" />
                </Link>
              </li>
            );
          })}
        </ul>
      </div>
    </section>
  );
}
