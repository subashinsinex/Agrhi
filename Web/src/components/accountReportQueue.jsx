import React, { useEffect, useRef, useState } from "react";
import { ChevronRight, X } from "lucide-react";
import { axiosInstance } from "../api/login";
import "./accountReportQueue.css";

const actions = {
  review: "Mark reviewed",
  dismiss: "Dismiss",
  warn: "Issue private warning",
  restrict: "Apply restriction",
  restore: "Remove restriction",
};
const reasons = {
  harassment: "Harassment or abuse",
  impersonation: "Impersonation",
  spam: "Spam",
  fraud: "Suspected fraud",
  inappropriate: "Inappropriate behavior",
  other: "Other",
};

function date(value) {
  return new Date(value).toLocaleString();
}

function restrictionLabel(state) {
  const scopes = [
    state.community_restricted && "Community participation",
    state.marketplace_restricted && "Marketplace publication",
  ].filter(Boolean);
  return scopes.length ? scopes.join(", ") : "No active restrictions";
}

export default function AccountReportQueue({ api, authConfig }) {
  const [filter, setFilter] = useState("pending");
  const [items, setItems] = useState([]);
  const [cursor, setCursor] = useState(null);
  const [loading, setLoading] = useState(false);
  const [error, setError] = useState("");
  const [selection, setSelection] = useState(null);
  const [moderating, setModerating] = useState(false);
  const [reportLimit, setReportLimit] = useState(null);
  const [customLimit, setCustomLimit] = useState(null);
  const [limitDraft, setLimitDraft] = useState("");
  const request = useRef(null);

  useEffect(() => {
    // Prevent a late response from a previous queue selection from replacing this one.
    const controller = new AbortController();
    request.current = controller;
    setItems([]);
    setCursor(null);
    fetchPage(api, authConfig, controller, filter, null, customLimit, setLoading, setError, setItems, setCursor, setReportLimit);
    return () => request.current?.abort();
  }, [api, authConfig, filter, customLimit]);

  function refresh(next = null) {
    request.current?.abort();
    const controller = new AbortController();
    request.current = controller;
    return fetchPage(api, authConfig, controller, filter, next, next ? reportLimit : customLimit,
      setLoading, setError, setItems, setCursor, setReportLimit);
  }

  return (
    <section className="cm-page">
      <div className="cm-heading">
        <div>
          <h2>Account reports</h2>
          {reportLimit != null && <p>Accounts with more than {reportLimit} unique reports.</p>}
        </div>
        <button type="button" className="cm-button cm-button--light" onClick={() => refresh()} disabled={loading}>Refresh</button>
      </div>
      <div className="cm-toolbar">
        <label>
          Review state{" "}
          <select value={filter} onChange={(event) => setFilter(event.target.value)}>
            <option value="pending">Needs review</option>
            <option value="reviewed">Reviewed</option>
            <option value="dismissed">Dismissed</option>
            <option value="">All review states</option>
          </select>
        </label>
        <form className="cm-account-cutoff" onSubmit={(event) => {
          event.preventDefault();
          const cutoff = Number(limitDraft);
          if (limitDraft !== "" && Number.isInteger(cutoff) && cutoff >= 0 && cutoff <= 2147483647) {
            setCustomLimit(cutoff);
          }
        }}>
          <label>
            Report cutoff
            <input type="number" min="0" max="2147483647" step="1" required
              placeholder={reportLimit == null ? undefined : String(reportLimit)}
              value={limitDraft} onChange={(event) => setLimitDraft(event.target.value)} />
          </label>
          <button type="submit" className="cm-button cm-button--green" disabled={loading || limitDraft === ""}>Apply</button>
          {customLimit != null && (
            <button type="button" className="cm-button cm-button--light" onClick={() => {
              setLimitDraft("");
              setCustomLimit(null);
            }}>Use default</button>
          )}
        </form>
      </div>
      {error && <p role="alert">{error}</p>}
      {loading && <p role="status">Loading account reports…</p>}
      {!error && !loading && !items.length && <p>No reports in this queue.</p>}
      <ul className="cm-account-queue" aria-label="Reported accounts">
        {items.map((item) => (
          <li key={item.id}>
            <button type="button" className="cm-account-queue-row" onClick={() => setSelection(item)}>
              <span className="cm-account-queue-identity">
                <strong>{item.display_name || "AGRHI member"}</strong>
                {item.category && <small>{item.category}</small>}
              </span>
              <span className="cm-account-queue-count">{item.report_count} {item.report_count === 1 ? "report" : "reports"}</span>
              <span className="cm-badge">{item.review_state === "pending" ? "Needs review" : item.review_state}</span>
              <ChevronRight size={17} aria-hidden="true" />
            </button>
          </li>
        ))}
      </ul>
      {cursor && <button type="button" className="cm-button cm-button--light" disabled={loading} onClick={() => refresh(cursor)}>Load more</button>}
      {selection && (moderating
        ? <ModerateAccount item={selection} api={api} authConfig={authConfig}
            onClose={() => setModerating(false)}
            onSaved={() => { setModerating(false); setSelection(null); refresh(); }} />
        : <AccountReportDetails item={selection} api={api} authConfig={authConfig}
            onClose={() => setSelection(null)} onModerate={() => setModerating(true)} />)}
    </section>
  );
}

async function fetchPage(api, authConfig, controller, filter, cursor, cutoff, setLoading, setError, setItems, setCursor, setReportLimit) {
  setLoading(true);
  setError("");
  try {
    const { data } = await axiosInstance.get(`${api}/reports`, {
      ...authConfig(), params: { content_type: "user", summary: true, status: filter || undefined, cursor, report_limit: cutoff }, signal: controller.signal,
    });
    if (controller.signal.aborted) return;
    setItems((previous) => cursor ? [...previous, ...data.items.filter((item) => !previous.some((row) => row.id === item.id))] : data.items);
    setCursor(data.next_cursor);
    setReportLimit(data.report_limit);
  } catch (error) {
    if (!controller.signal.aborted) setError(error.response?.data?.message || "Could not load account reports. Try refreshing.");
  } finally {
    if (!controller.signal.aborted) setLoading(false);
  }
}

function AccountReportDetails({ item, api, authConfig, onClose, onModerate }) {
  const dialog = useRef(null);
  const request = useRef(null);
  const [reports, setReports] = useState([]);
  const [cursor, setCursor] = useState(null);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState("");
  const [failedCursor, setFailedCursor] = useState(null);

  const load = React.useCallback(async (next = null) => {
    request.current?.abort();
    const controller = new AbortController();
    request.current = controller;
    setLoading(true);
    setError("");
    try {
      const { data } = await axiosInstance.get(`${api}/user-cases/${item.id}/reports`, {
        ...authConfig(), params: { cursor: next }, signal: controller.signal,
      });
      if (controller.signal.aborted) return;
      setReports((previous) => next ? [...previous, ...data.items] : data.items);
      setCursor(data.next_cursor);
    } catch (failure) {
      if (controller.signal.aborted) return;
      setFailedCursor(next);
      setError(failure.response?.data?.message || "Could not load the individual reports.");
    } finally {
      if (!controller.signal.aborted) setLoading(false);
    }
  }, [api, authConfig, item.id]);

  useEffect(() => {
    const element = dialog.current;
    element.showModal();
    return () => element.close();
  }, []);

  useEffect(() => {
    load();
    return () => request.current?.abort();
  }, [load]);

  return (
    <dialog className="cm-modal cm-account-details" ref={dialog} aria-labelledby="account-reports-title"
      onCancel={(event) => { event.preventDefault(); onClose(); }}>
      <button type="button" className="cm-modal-close" aria-label="Close account reports" onClick={onClose}><X size={20} /></button>
      <h2 id="account-reports-title">{item.display_name || "AGRHI member"}</h2>
      {item.category && <p className="cm-account-category">{item.category}</p>}
      <p>{item.report_count} unique reports · {restrictionLabel(item)}</p>
      {item.subject_id && (
        <p className="cm-account-id">Account ID <code>{item.subject_id}</code></p>
      )}
      {item.moderation_block_reason && (
        <p className="cm-account-moderation-note">
          {item.moderation_block_reason === "self"
            ? "You cannot moderate your own account."
            : "Moderation actions are unavailable for administrator accounts."}
        </p>
      )}
      {loading && <p role="status">Loading reports…</p>}
      {error && <p role="alert">{error} <button type="button" onClick={() => load(failedCursor)}>Retry</button></p>}
      {!loading && !error && reports.length === 0 && <p>No individual reports are available.</p>}
      {reports.length > 0 && (
        <ul className="cm-report-list cm-account-report-list" aria-label="Individual reports">
          {reports.map((report) => (
            <li key={report.id} className="cm-report-row">
              <div>
                <strong>{reasons[report.reason] || report.reason}</strong>
                {report.description && <p>{report.description}</p>}
              </div>
              <time dateTime={report.created_at}>{date(report.created_at)}</time>
            </li>
          ))}
        </ul>
      )}
      {cursor && !error && <button type="button" className="cm-button cm-button--light" disabled={loading} onClick={() => load(cursor)}>Earlier reports</button>}
      <div className="cm-card-footer">
        <AccountHistory api={api} authConfig={authConfig} id={item.id} />
        <div className="cm-actions">
          {item.subject_id && (
            <a className="cm-button cm-button--light" href={`/userManage?userId=${encodeURIComponent(item.subject_id)}`}>
              Open in User Management
            </a>
          )}
          {!item.moderation_block_reason && (
            <button type="button" className="cm-button cm-button--green" onClick={onModerate}>Moderate account</button>
          )}
        </div>
      </div>
    </dialog>
  );
}

function AccountHistory({ api, authConfig, id }) {
  const [records, setRecords] = useState(null);
  const [cursor, setCursor] = useState(null);
  const [loading, setLoading] = useState(false);
  const [error, setError] = useState("");

  async function load(next = null) {
    setLoading(true);
    setError("");
    try {
      const { data } = await axiosInstance.get(`${api}/user-cases/${id}/history`, { ...authConfig(), params: { cursor: next } });
      setRecords((previous) => next ? [...previous, ...data.items] : data.items);
      setCursor(data.next_cursor);
    } catch {
      setError("Could not load moderation history.");
    } finally {
      setLoading(false);
    }
  }

  return (
    <details onToggle={(event) => { if (event.currentTarget.open && !records && !loading) load(); }}>
      <summary>Moderation history</summary>
      {loading && <p role="status">Loading history…</p>}
      {error && <p role="alert">{error} <button onClick={() => load()}>Retry</button></p>}
      {records?.length === 0 && <p>No actions recorded in the current retention window.</p>}
      {records?.map((entry) => (
        <article key={entry.id} className="cm-history-row">
          <strong>{actions[entry.action]}</strong> · <time dateTime={entry.created_at}>{date(entry.created_at)}</time>
          <p>Moderator {entry.admin_id || "removed account"}</p>
          <p>{entry.reason}</p>
          <p>{restrictionLabel(entry.previous_state)} → {restrictionLabel(entry.new_state)}</p>
        </article>
      ))}
      {cursor && <button type="button" disabled={loading} onClick={() => load(cursor)}>Earlier actions</button>}
    </details>
  );
}

function ModerateAccount({ item, api, authConfig, onClose, onSaved }) {
  const dialog = useRef(null);
  const requestId = useRef(null);
  const [action, setAction] = useState("review");
  const [scope, setScope] = useState("community");
  const [reason, setReason] = useState("");
  const [message, setMessage] = useState("");
  const [saving, setSaving] = useState(false);
  const [error, setError] = useState("");
  useEffect(() => { dialog.current.showModal(); }, []);

  async function submit(event) {
    event.preventDefault();
    if (saving) return;
    setSaving(true);
    setError("");
    try {
      requestId.current ??= window.crypto.randomUUID();
      await axiosInstance.post(`${api}/user-cases/${item.id}/actions`, {
        request_id: requestId.current, action, reason, scope, member_message: action === "warn" ? message : undefined,
      }, authConfig());
      onSaved();
    } catch (failure) {
      setError(failure.response?.data?.message || "Could not save the moderation action. Try again.");
      if (failure.response?.status >= 400 && failure.response?.status < 500) requestId.current = null;
    } finally {
      setSaving(false);
    }
  }

  return (
    <dialog className="cm-modal cm-account-dialog" ref={dialog} aria-labelledby="account-action-title" onCancel={(event) => {
      event.preventDefault();
      if (!saving) onClose();
    }}>
      <h2 id="account-action-title">Moderate {item.display_name || "account"}</h2>
      {item.category && <p className="cm-account-category">{item.category}</p>}
      <form onSubmit={submit}>
        <fieldset disabled={saving}>
          <label>Action<select value={action} onChange={(event) => setAction(event.target.value)}>
            {Object.entries(actions).map(([value, label]) => <option key={value} value={value}>{label}</option>)}
          </select></label>
          {["restrict", "restore"].includes(action) && <label>Scope<select value={scope} onChange={(event) => setScope(event.target.value)}>
            <option value="community">Community participation</option><option value="marketplace">Marketplace publication</option>
          </select></label>}
          <label>Internal reason<textarea required maxLength={1000} rows={3} value={reason} onChange={(event) => setReason(event.target.value)} /></label>
          {action === "warn" && <label>Private warning for the account<textarea required maxLength={1000} rows={3} value={message} onChange={(event) => setMessage(event.target.value)} /></label>}
        </fieldset>
        {error && <p role="alert">{error}</p>}
        <div className="cm-actions">
          <button type="button" className="cm-button cm-button--light" disabled={saving} onClick={onClose}>Cancel</button>
          <button className="cm-button cm-button--green" type="submit" disabled={saving}>{saving ? "Saving…" : "Save action"}</button>
        </div>
      </form>
    </dialog>
  );
}
