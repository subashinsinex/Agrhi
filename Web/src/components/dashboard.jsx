import { RecordViewBar, useRecordView } from "./admin/RecordView";
import { ArrowUpRight, Leaf } from "lucide-react";
import { Link } from "react-router-dom";
import { ADMIN_GROUPS } from "../data/adminModules";
import { HOME_ASSETS } from "../data/publicPages";

export default function Dashboard() {
  const [view, setView] = useRecordView("dashboard");
  return (
    <div className="admin-dashboard">
      <header className="admin-dashboard-hero" style={{ "--ops-hero-image": `url("${HOME_ASSETS}/fields-1280.webp")` }}>
        <p className="admin-dashboard-kicker"><Leaf aria-hidden="true" />AGRHI administration</p>
        <h1>Manage AGRHI</h1>
        <p>Access the tools for farm operations, marketplace activity, reporting, and member support.</p>
      </header>
      <RecordViewBar title="Admin tools" view={view} onChange={setView} />
      <div className="admin-dashboard-groups admin-records" data-view={view}>
        {ADMIN_GROUPS.map(({ title, modules }) => (
          <section className="admin-dashboard-group" key={title}>
            <h2>{title}</h2>
            <ul>
              {modules.filter((module) => module.description).map(({ path, title: label, description, icon: Icon }) => (
                <li key={path}>
                  <Link to={path}>
                    <span className="admin-dashboard-symbol"><Icon aria-hidden="true" /></span>
                    <span><strong>{label}</strong><small>{description}</small></span>
                    <ArrowUpRight aria-hidden="true" />
                  </Link>
                </li>
              ))}
            </ul>
          </section>
        ))}
      </div>
    </div>
  );
}
