import { RecordViewBar, useRecordView } from "./admin/RecordView";
import { ArrowRight, CheckCircle2, Flag, MessageSquare, RefreshCw, TriangleAlert, UserX } from "lucide-react";
import { Link } from "react-router-dom";
import { ADMIN_GROUPS } from "../data/adminModules";
import { HOME_ASSETS } from "../data/publicPages";
import { useDashboardSummary } from "../hooks/useDashboardSummary";
import "./admin/dashboard.css";

// Pairs groups of the same size, so each dashboard row lines up.
const DASHBOARD_GROUPS = ["Workspace", "Marketplace", "Farm operations", "Reports & support"]
  .map((title) => ADMIN_GROUPS.find((group) => group.title === title));
const number = new Intl.NumberFormat();
const weekday = new Intl.DateTimeFormat(undefined, { weekday: "short", timeZone: "UTC" });
const shortDay = new Intl.DateTimeFormat(undefined, { weekday: "narrow", timeZone: "UTC" });
const fullDay = new Intl.DateTimeFormat(undefined, { weekday: "long", month: "short", day: "numeric", timeZone: "UTC" });

const QUEUES = [
  { key: "content", title: "Reported content", to: "/content-moderation", Icon: Flag },
  { key: "accounts", title: "Reported accounts", to: "/content-moderation?queue=accounts", Icon: UserX },
  { key: "feedback", title: "New feedback", to: "/feedback", Icon: MessageSquare },
];

function Figure({ label, to, source, note }) {
  const failed = source?.error;
  return (
    <li>
      <Link to={to}>
        <span className="dash-figure-label">{label}</span>
        {source
          ? <strong>{failed ? "–" : number.format(source.count)}{source.more && "+"}</strong>
          : <span className="dash-skeleton" aria-label="Loading" role="img" />}
        <span className="dash-figure-note">{failed ? "Could not load" : source ? note(source) : "\u00a0"}</span>
      </Link>
    </li>
  );
}

function combineReports(content, accounts) {
  if (!content || !accounts) return undefined;
  if (content.error || accounts.error) return { error: true };
  return { count: content.count + accounts.count, more: accounts.more, urgent: content.urgent };
}

function Queue({ title, to, Icon, source }) {
  const waiting = source?.count > 0;
  let detail = "Checking…";
  if (source?.error) detail = "Could not load. Open the page or refresh.";
  else if (source) detail = waiting ? source.latest || "Open to see the details" : "Nothing waiting";
  return (
    <li>
      <Link to={to} data-waiting={waiting || undefined}>
        <span className="dash-queue-icon">
          {source?.error ? <TriangleAlert aria-hidden="true" /> : source && !waiting ? <CheckCircle2 aria-hidden="true" /> : <Icon aria-hidden="true" />}
        </span>
        <span className="dash-queue-text">
          <strong>{title}</strong>
          <span>{detail}</span>
        </span>
        {waiting && <span className="dash-queue-count">{number.format(source.count)}{source.more && "+"} waiting</span>}
        <ArrowRight aria-hidden="true" />
      </Link>
    </li>
  );
}

// The server groups activity by India Standard Time and leaves out days with none.
function lastSevenDays() {
  const today = Date.parse(new Date(Date.now() + 5.5 * 3600000).toISOString().slice(0, 10));
  return Array.from({ length: 7 }, (_, index) => new Date(today - (6 - index) * 86400000));
}

function VisitorBars({ title, unit, source, data, peak }) {
  const days = lastSevenDays().map((day) => {
    const iso = day.toISOString().slice(0, 10);
    return { day, iso, visitors: data.daily.find((row) => row.date === iso && row.source === source)?.visitors ?? 0 };
  });
  return (
    <div className="dash-visitors">
      <h3>{title}</h3>
      <p><strong>{number.format(data.totals[source].visitors)}</strong> {unit}</p>
      <ol aria-label={`${title}: ${unit} per day`}>
        {days.map(({ day, iso, visitors }) => (
          <li key={iso} title={`${fullDay.format(day)}: ${number.format(visitors)}`}>
            <span className="dash-bar" aria-hidden="true"><span style={{ height: `${(visitors / peak) * 100}%` }} /></span>
            <span className="dash-bar-day" aria-hidden="true">{weekday.format(day)}</span>
            <span className="dash-bar-day dash-bar-day--short" aria-hidden="true">{shortDay.format(day)}</span>
            <span className="dash-sr">{fullDay.format(day)}: {number.format(visitors)}</span>
          </li>
        ))}
      </ol>
    </div>
  );
}

export default function Dashboard() {
  const [view, setView] = useRecordView("dashboard");
  const { summary, loading, refresh } = useDashboardSummary();
  const { members, farms, listings, content, accounts, visitors } = summary;
  // Both charts share one scale so their bars can be compared.
  const peak = Math.max(1, ...(visitors?.daily ?? []).map((row) => row.visitors));

  return (
    <div className="dash">
      <header className="dash-head" style={{ "--ops-hero-image": `url("${HOME_ASSETS}/fields-1280.webp")` }}>
        <div className="dash-head-top">
          <h1>Manage AGRHI</h1>
          <button type="button" onClick={refresh} disabled={loading}>
            <RefreshCw aria-hidden="true" />{loading ? "Loading…" : "Refresh"}
          </button>
        </div>
        <ul className="dash-figures" aria-label="Key figures">
          <Figure label="Members" to="/userManage" source={members} note={() => "Registered accounts"} />
          <Figure label="Farms" to="/farmcrop" source={farms} note={() => "Active farm records"} />
          <Figure label="Available listings" to="/marketplace-management" source={listings} note={({ total }) => `Of ${number.format(total)} in the marketplace`} />
          <Figure label="Reports to review" to="/content-moderation" source={combineReports(content, accounts)}
            note={({ count, urgent }) => urgent ? `${number.format(urgent)} high priority` : count ? "None high priority" : "All reviewed"} />
        </ul>
      </header>

      <div className="dash-now">
        <section className="dash-panel" aria-labelledby="dash-attention">
          <h2 id="dash-attention">Needs attention</h2>
          <ul className="dash-queues">
            {QUEUES.map(({ key, ...queue }) => <Queue key={key} {...queue} source={summary[key]} />)}
          </ul>
        </section>
        <section className="dash-panel" aria-labelledby="dash-visitors">
          <div className="dash-panel-head">
            <h2 id="dash-visitors">Visitors, last 7 days</h2>
            <Link to="/visitor-analytics">Details<ArrowRight aria-hidden="true" /></Link>
          </div>
          {visitors?.error && <p className="dash-empty">Visitor activity could not be loaded.</p>}
          {!visitors && <p className="dash-empty" role="status">Loading visitor activity…</p>}
          {visitors?.totals && (
            <div className="dash-visitor-pair">
              <VisitorBars title="Website" unit="unique browsers" source="web" data={visitors} peak={peak} />
              <VisitorBars title="Mobile app" unit="unique installations" source="app" data={visitors} peak={peak} />
            </div>
          )}
        </section>
      </div>

      <RecordViewBar title="Admin tools" view={view} onChange={setView} />
      <div className="dash-tools" data-view={view}>
        {DASHBOARD_GROUPS.map(({ title, modules }) => (
          <section key={title}>
            <h3>{title}</h3>
            <ul>
              {modules.filter((module) => module.description).map(({ path, title: label, description, icon: Icon }) => (
                <li key={path}>
                  <Link to={path}>
                    <Icon aria-hidden="true" />
                    <span><strong>{label}</strong>{view === "list" && <small>{description}</small>}</span>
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
