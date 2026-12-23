import { useEffect, useState } from "react";
import { Globe, Smartphone } from "lucide-react";
import { axiosInstance } from "../../api/login";
import "./visitorAnalytics.css";

const sources = [
  { key: "web", title: "Website", visitors: "Unique browsers", events: "Page views", Icon: Globe },
  { key: "app", title: "Mobile app", visitors: "Unique installations", events: "App opens", Icon: Smartphone },
];
const number = new Intl.NumberFormat();
const date = new Intl.DateTimeFormat(undefined, { month: "short", day: "numeric", timeZone: "UTC" });
const zero = { visitors: 0, events: 0, visits: 0 };

export default function VisitorAnalytics() {
  const [days, setDays] = useState("30");
  const [attempt, setAttempt] = useState(0);
  const [result, setResult] = useState(null);

  useEffect(() => {
    const controller = new AbortController();
    const accessToken = localStorage.getItem("access_token");
    axiosInstance.get("/api/analytics/summary", {
      params: { days },
      headers: { Authorization: `Bearer ${accessToken}` },
      signal: controller.signal,
    }).then(({ data }) => {
      if (!controller.signal.aborted) setResult({ data });
    }).catch(() => {
      if (!controller.signal.aborted) setResult({ error: true });
    });
    return () => controller.abort();
  }, [days, attempt]);

  const daily = new Map();
  for (const row of result?.data?.daily ?? []) {
    if (!daily.has(row.date)) daily.set(row.date, {});
    daily.get(row.date)[row.source] = row;
  }

  return (
    <div className="visitor-analytics">
      <div className="visitor-analytics-controls">
        <p>A website visit starts after 30 minutes without a page view. Unique counts are estimated from browser profiles and app installations. Dates use India Standard Time.</p>
        <label>
          Date range
          <select value={days} onChange={(event) => {
            setResult(null);
            setDays(event.target.value);
          }}>
            <option value="7">Last 7 days</option>
            <option value="30">Last 30 days</option>
          </select>
        </label>
      </div>
      {!result && <div className="admin-profile-state" role="status">Loading visitor activity…</div>}
      {result?.error && (
        <div className="admin-profile-state">
          <p role="alert">Visitor activity could not be loaded.</p>
          <button type="button" onClick={() => {
            setResult(null);
            setAttempt((current) => current + 1);
          }}>Try again</button>
        </div>
      )}
      {result?.data && (
        <>
          <div className="visitor-analytics-totals">
            {sources.map(({ key, title, visitors, events, Icon }) => (
              <section className="visitor-analytics-panel" data-source={key} key={key}>
                <h2><Icon size={20} aria-hidden="true" />{title}</h2>
                <dl>
                  {key === "web" && <div><dt>Visits</dt><dd>{number.format(result.data.totals.web.visits ?? 0)}</dd></div>}
                  <div><dt>{visitors}</dt><dd>{number.format(result.data.totals[key].visitors)}</dd></div>
                  <div><dt>{events}</dt><dd>{number.format(result.data.totals[key].events)}</dd></div>
                </dl>
              </section>
            ))}
          </div>
          {daily.size === 0 ? (
            <div className="admin-profile-state" role="status">No visitor activity recorded in this period.</div>
          ) : (
            <section className="visitor-analytics-panel" aria-labelledby="visitor-daily-title">
              <h2 id="visitor-daily-title">Daily activity</h2>
              <table>
                <thead><tr><th scope="col">Date</th><th scope="col">Website</th><th scope="col">Mobile app</th></tr></thead>
                <tbody>
                  {Array.from(daily, ([day, counts]) => (
                    <tr key={day}>
                      <th scope="row"><time dateTime={day}>{date.format(new Date(day))}</time></th>
                      {sources.map(({ key }) => {
                        const { visitors, events, visits = 0 } = counts[key] ?? zero;
                        return (
                          <td key={key}>
                            <strong>{number.format(visitors)} unique</strong>
                            {key === "web" && <span>{number.format(visits)} {visits === 1 ? "visit" : "visits"}</span>}
                            <span>{number.format(events)} {key === "web" ? (events === 1 ? "view" : "views") : (events === 1 ? "open" : "opens")}</span>
                          </td>
                        );
                      })}
                    </tr>
                  ))}
                </tbody>
              </table>
            </section>
          )}
        </>
      )}
    </div>
  );
}
