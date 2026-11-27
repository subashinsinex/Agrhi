import React, { useEffect, useRef, useState } from "react";
import { axiosInstance } from "../api/login";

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
  const request = useRef(null);

  useEffect(() => {
    // Prevent a late response from a previous queue selection from replacing this one.
    const controller = new AbortController();
    request.current = controller;
    setItems([]);
    setCursor(null);
    fetchPage(api, authConfig, controller, filter, null, setLoading, setError, setItems, setCursor);
    return () => request.current?.abort();
  }, [api, authConfig, filter]);

  function refresh(next = null) {
    request.current?.abort();
    const controller = new AbortController();
    request.current = controller;
    return fetchPage(api, authConfig, controller, filter, next, setLoading, setError, setItems, setCursor);
  }

  return (
    <section className="cm-page">
      <div className="cm-heading">
        <div><h1>Account reports</h1><p>Review reported accounts and manage private warnings and restrictions.</p></div>
        <button type="button" className="cm-button cm-button--light" onClick={() => refresh()} disabled={loading}>Refresh</button>
      </div>
      <div className="cm-toolbar">
        <label>
          Review state{" "}
          <select value={filter} onChange={(event) => setFilter(event.target.value)}>
            <option value="pending">Needs review</option>
            <option value="reviewed">Reviewed</option>
            <option value="dismissed">Dismissed</option>
            <option value="">All reports</option>
          </select>
        </label>
      </div>
      {error && <p role="alert">{error}</p>}
      {loading && <p role="status">Loading account reports…</p>}
      {!error && !loading && !items.length && <p>No reports in this queue.</p>}
      <div className="cm-list">
        {items.map((item) => (
          <article className="cm-card" key={item.id}>
            <div className="cm-card-top">
              <div className="cm-content-preview">
                <h2>{item.display_name || "AGRHI member"}</h2>
                <small>{item.subject_id}</small>
                <p>{item.report_count} unique {item.report_count === 1 ? "reporter" : "reporters"}</p>
              </div>
              <span className="cm-badge">{item.review_state}</span>
            </div>
            <p>{restrictionLabel(item)}</p>
            <div className="cm-report-list">
              {item.reports.map((report) => (
                <div key={report.id} className="cm-report-row">
                  <div><strong>{reasons[report.reason] || report.reason}</strong><p>{report.description}</p></div>
                  <time dateTime={report.created_at}>{date(report.created_at)}</time>
                </div>
              ))}
            </div>
            <div className="cm-card-footer">
              <AccountHistory key={`${item.id}-${item.updated_at}`} api={api} authConfig={authConfig} id={item.id} />
              <button type="button" className="cm-button cm-button--green" onClick={() => setSelection(item)}>Moderate account</button>
            </div>
          </article>
        ))}
      </div>
      {cursor && <button type="button" className="cm-button cm-button--light" disabled={loading} onClick={() => refresh(cursor)}>Load more</button>}
      {selection && <ModerateAccount item={selection} api={api} authConfig={authConfig}
        onClose={() => setSelection(null)} onSaved={() => { setSelection(null); refresh(); }} />}
    </section>
  );
}

async function fetchPage(api, authConfig, controller, filter, cursor, setLoading, setError, setItems, setCursor) {
  setLoading(true);
  setError("");
  try {
    const { data } = await axiosInstance.get(`${api}/reports`, {
      ...authConfig(), params: { content_type: "user", status: filter || undefined, cursor }, signal: controller.signal,
    });
    if (controller.signal.aborted) return;
    setItems((previous) => cursor ? [...previous, ...data.items.filter((item) => !previous.some((row) => row.id === item.id))] : data.items);
    setCursor(data.next_cursor);
  } catch (error) {
    if (!controller.signal.aborted) setError(error.response?.data?.message || "Could not load account reports. Try refreshing.");
  } finally {
    if (!controller.signal.aborted) setLoading(false);
  }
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
