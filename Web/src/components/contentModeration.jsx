import { RecordViewBar, useRecordView } from "./admin/RecordView";
import React, { useCallback, useEffect, useMemo, useState } from "react";
import {
  AlertTriangle,
  Check,
  ChevronDown,
  ChevronUp,
  Clock3,
  Eye,
  Flag,
  LoaderCircle,
  MessageSquareText,
  RefreshCw,
  Search,
  Settings2,
  ShieldAlert,
  Store,
  UsersRound,
  X,
} from "lucide-react";
import { axiosInstance } from "../api/login";
import { SERVER_ADDR } from "../constant";
import AccountReportQueue from "./accountReportQueue";
import ModalDialog from "./ModalDialog";

const API = `${SERVER_ADDR}/api/moderation/admin`;
const REASONS = {
  inappropriate: "Inappropriate or offensive content",
  misleading: "Misleading or false information",
  spam: "Spam or duplicate content",
  fraud: "Fraudulent or suspicious activity",
  harassment: "Harassment or abusive content",
  copyright: "Copyright or ownership violation",
  other: "Other",
};
const TYPES = {
  farm_product: "Farmer product",
  retail_product: "Retailer product",
  community_post: "Community post",
  community_comment: "Community comment or reply",
};

function authConfig() {
  return { headers: { Authorization: `Bearer ${localStorage.getItem("access_token")}` } };
}

function formatDate(value) {
  if (!value) return "Date unavailable";
  const date = new Date(value);
  return Number.isNaN(date.getTime()) ? "Date unavailable" : date.toLocaleString();
}

function ContentReports() {
  const [view, setView] = useRecordView("content-reports", "list");
  const [items, setItems] = useState([]);
  const [loading, setLoading] = useState(true);
  const [refreshing, setRefreshing] = useState(false);
  const [error, setError] = useState("");
  const [query, setQuery] = useState("");
  const [typeFilter, setTypeFilter] = useState("all");
  const [statusFilter, setStatusFilter] = useState("all");
  const [priorityFilter, setPriorityFilter] = useState("all");
  const [reviewFilter, setReviewFilter] = useState("needs_review");
  const [expanded, setExpanded] = useState("");
  const [histories, setHistories] = useState({});
  const [historyErrors, setHistoryErrors] = useState({});
  const [actionTarget, setActionTarget] = useState(null);
  const [actionName, setActionName] = useState("");
  const [remarks, setRemarks] = useState("");
  const [savingAction, setSavingAction] = useState(false);
  const [settings, setSettings] = useState(null);
  const [settingsOpen, setSettingsOpen] = useState(false);
  const [savingSettings, setSavingSettings] = useState(false);
  const [notice, setNotice] = useState("");

  const fetchItems = useCallback(async (quiet = false) => {
    if (quiet) setRefreshing(true);
    else setLoading(true);
    setError("");
    try {
      const allReports = [];
      let offset = 0;
      let page = [];
      do {
        const response = await axiosInstance.get(`${API}/reports`, {
          ...authConfig(),
          params: { limit: 200, offset },
        });
        page = Array.isArray(response.data?.reports) ? response.data.reports : [];
        allReports.push(...page);
        offset += page.length;
      } while (page.length === 200);
      setItems(allReports);
    } catch (requestError) {
      setError(
        requestError.response?.status === 403
          ? "This account cannot access moderation reports. Sign in with an administrator account."
          : requestError.response?.data?.message || "Could not load moderation reports.",
      );
    } finally {
      setLoading(false);
      setRefreshing(false);
    }
  }, []);

  useEffect(() => {
    fetchItems();
  }, [fetchItems]);

  const filteredItems = useMemo(() => {
    const term = query.trim().toLowerCase();
    return items.filter((item) => {
      const content = item.content || {};
      const typeMatches =
        typeFilter === "all" ||
        (typeFilter === "marketplace"
          ? item.content_type === "farm_product" || item.content_type === "retail_product"
          : item.content_type === "community_post" || item.content_type === "community_comment");
      const statusMatches = statusFilter === "all" || item.status === statusFilter;
      const priorityMatches = priorityFilter === "all" || item.priority === priorityFilter;
      const reviewMatches = reviewFilter === "all"
        || (reviewFilter === "needs_review" && !item.reviewed_at)
        || (reviewFilter === "reviewed" && Boolean(item.reviewed_at));
      const searchMatches =
        !term ||
        [content.title, content.description, item.content_id, item.content_type, item.content_owner_id]
          .filter(Boolean)
          .some((value) => String(value).toLowerCase().includes(term)) ||
        (item.reports || []).some((report) =>
          `${report.reason} ${report.description || ""} ${report.reporter_id || ""}`.toLowerCase().includes(term),
        );
      return typeMatches && statusMatches && priorityMatches && reviewMatches && searchMatches;
    });
  }, [items, query, typeFilter, statusFilter, priorityFilter, reviewFilter]);

  const startAction = (item, action) => {
    setActionTarget(item);
    setActionName(action);
    setRemarks("");
  };

  const applyAction = async () => {
    if (!actionTarget || !actionName) return;
    setSavingAction(true);
    try {
      await axiosInstance.post(
        `${API}/reports/${actionTarget.moderation_id}/actions`,
        { action: actionName, remarks },
        authConfig(),
      );
      setActionTarget(null);
      setActionName("");
      setNotice("Moderation action saved.");
      await fetchItems(true);
    } catch (requestError) {
      setNotice(requestError.response?.data?.message || "Could not apply that action.");
    } finally {
      setSavingAction(false);
    }
  };

  const loadHistory = async (item) => {
    const id = item.moderation_id;
    setHistoryErrors((current) => ({ ...current, [id]: false }));
    try {
      const response = await axiosInstance.get(`${API}/reports/${id}/history`, authConfig());
      setHistories((current) => ({ ...current, [id]: response.data?.history || [] }));
    } catch {
      setHistoryErrors((current) => ({ ...current, [id]: true }));
    }
  };

  const toggleHistory = async (item) => {
    const id = item.moderation_id;
    if (expanded === id) {
      setExpanded("");
      return;
    }
    setExpanded(id);
    if (histories[id] && !historyErrors[id]) return;
    await loadHistory(item);
  };

  const openSettings = async () => {
    try {
      const response = await axiosInstance.get(`${API}/settings`, authConfig());
      setSettings(response.data?.settings || null);
      setSettingsOpen(true);
    } catch (requestError) {
      setNotice(requestError.response?.data?.message || "Could not load report thresholds.");
    }
  };

  const saveSettings = async () => {
    setSavingSettings(true);
    try {
      const body = {
        high_priority_threshold: Number(settings.high_priority_threshold),
        auto_hide_threshold: Number(settings.auto_hide_threshold),
        critical_threshold: Number(settings.critical_threshold),
      };
      await axiosInstance.put(`${API}/settings`, body, authConfig());
      setSettingsOpen(false);
      setNotice("Report thresholds updated.");
      await fetchItems(true);
    } catch (requestError) {
      setNotice(requestError.response?.data?.message || "Could not save report thresholds.");
    } finally {
      setSavingSettings(false);
    }
  };

  const counts = useMemo(
    () => ({
      total: items.length,
      needsReview: items.filter((item) => !item.reviewed_at).length,
      reviewed: items.filter((item) => Boolean(item.reviewed_at)).length,
      high: items.filter((item) => item.priority === "high").length,
      critical: items.filter((item) => item.priority === "critical").length,
      hidden: items.filter((item) => item.status === "hidden" || item.status === "suspended").length,
    }),
    [items],
  );
  const caughtUp = reviewFilter === "needs_review"
    && counts.needsReview === 0
    && !query
    && typeFilter === "all"
    && statusFilter === "all"
    && priorityFilter === "all";

  return (
    <section className="cm-page">
      <div className="cm-heading">
        <div>
          <h2>Content reports</h2>
          <p>Review Marketplace listings, Community posts, comments, and replies reported by users.</p>
        </div>
        <div className="cm-heading-actions">
          <button className="cm-button cm-button--light" onClick={openSettings} type="button"><Settings2 size={17} /> Thresholds</button>
          <button className="cm-button cm-button--green" onClick={() => fetchItems(true)} disabled={refreshing} type="button">
            {refreshing ? <LoaderCircle className="cm-spin" size={17} /> : <RefreshCw size={16} />} Refresh
          </button>
        </div>
      </div>

      {notice && <div className="cm-notice" role="status"><span>{notice}</span><button onClick={() => setNotice("")} aria-label="Dismiss"><X size={15} /></button></div>}

      <div className="cm-stats">
        <Stat icon={<Flag size={18} />} label="Reported items" value={counts.total} />
        <Stat icon={<AlertTriangle size={18} />} label="High priority" value={counts.high} tone="amber" />
        <Stat icon={<ShieldAlert size={18} />} label="Critical" value={counts.critical} tone="red" />
        <Stat icon={<Eye size={18} />} label="Hidden or suspended" value={counts.hidden} tone="slate" />
      </div>

      <div className="cm-review-queues" role="group" aria-label="Filter reports by review state">
        <button className={reviewFilter === "needs_review" ? "is-active" : ""} onClick={() => setReviewFilter("needs_review")} aria-pressed={reviewFilter === "needs_review"} type="button">
          Needs review <span>{counts.needsReview}</span>
        </button>
        <button className={reviewFilter === "all" ? "is-active" : ""} onClick={() => setReviewFilter("all")} aria-pressed={reviewFilter === "all"} type="button">
          All reports <span>{counts.total}</span>
        </button>
        <button className={reviewFilter === "reviewed" ? "is-active" : ""} onClick={() => setReviewFilter("reviewed")} aria-pressed={reviewFilter === "reviewed"} type="button">
          Reviewed <span>{counts.reviewed}</span>
        </button>
      </div>

      <div className="cm-toolbar">
        <label className="cm-search"><Search size={17} /><input aria-label="Search reports by content, reason, owner, or reporter" value={query} onChange={(event) => setQuery(event.target.value)} placeholder="Search content, report reasons, owners…" /></label>
        <select value={typeFilter} onChange={(event) => setTypeFilter(event.target.value)} aria-label="Content type">
          <option value="all">All content</option><option value="marketplace">Marketplace</option><option value="community">Community</option>
        </select>
        <select value={statusFilter} onChange={(event) => setStatusFilter(event.target.value)} aria-label="Moderation status">
          <option value="all">All statuses</option><option value="visible">Visible</option><option value="hidden">Hidden</option><option value="suspended">Suspended</option><option value="removed">Removed</option>
        </select>
        <select value={priorityFilter} onChange={(event) => setPriorityFilter(event.target.value)} aria-label="Priority">
          <option value="all">All priorities</option><option value="critical">Critical</option><option value="high">High</option><option value="normal">Normal</option>
        </select>
      </div>

      <RecordViewBar title="Reported content" count={loading ? undefined : filteredItems.length} view={view} onChange={setView} />
      {loading ? (
        <div className="cm-state"><LoaderCircle className="cm-spin" size={28} /><span>Loading reports…</span></div>
      ) : error ? (
        <div className="cm-state cm-state--error"><AlertTriangle size={24} /><strong>{error}</strong><button className="cm-button cm-button--light" onClick={() => fetchItems()} type="button">Try again</button></div>
      ) : filteredItems.length === 0 ? (
        <div className="cm-state"><Check size={26} /><strong>{caughtUp ? "You’re all caught up." : "No reports match these filters."}</strong><span>{caughtUp ? "New reports from users will appear in this queue." : "Try changing the filters or refresh the list."}</span></div>
      ) : (
        <div className="cm-list admin-records" data-view={view} id="cm-report-list">
          {filteredItems.map((item) => {
            const content = item.content || {};
            const reports = item.reports || [];
            const isCommunity = item.content_type.startsWith("community_");
            const history = histories[item.moderation_id];
            return (
              <article className="cm-card" key={item.moderation_id}>
                <div className="cm-card-top">
                  <div className="cm-content-type">
                    <span className={`cm-type-icon ${isCommunity ? "cm-type-icon--community" : ""}`}>{isCommunity ? <UsersRound size={18} /> : <Store size={18} />}</span>
                    <div><strong>{TYPES[item.content_type] || item.content_type}</strong><small>Content ID: {item.content_id}</small></div>
                  </div>
                  <div className="cm-badges">
                    <span className={`cm-badge cm-badge--${item.priority}`}>{item.priority} priority</span>
                    <span className={`cm-badge cm-badge--status-${item.status}`}>{item.status}</span>
                    <span className={`cm-badge ${item.reviewed_at ? "cm-badge--reviewed" : "cm-badge--needs-review"}`}>
                      {item.reviewed_at ? "Reviewed" : "Needs review"}
                    </span>
                  </div>
                </div>
                <div className="cm-content-preview">
                  <h2>{content.title || "Content unavailable"}</h2>
                  {content.description && content.description !== content.title && <p>{content.description}</p>}
                  {content.owner_id && <small>Owner ID: {content.owner_id}</small>}
                </div>
                <div className="cm-card-meta">
                  <span><Flag size={15} /> {item.report_count} unique reporter{item.report_count === 1 ? "" : "s"}</span>
                  <span><Clock3 size={15} /> Updated {formatDate(item.updated_at)}</span>
                </div>
                <div className="cm-report-list">
                  <div className="cm-section-label"><MessageSquareText size={15} /> REPORT DETAILS</div>
                  {reports.map((report) => (
                    <div className="cm-report-row" key={report.id}>
                      <div><strong>{REASONS[report.reason] || report.reason}</strong><p>{report.description || "No additional details provided."}</p></div>
                      <time>{formatDate(report.created_at)}</time>
                    </div>
                  ))}
                </div>
                <div className="cm-card-footer">
                  <button className="cm-text-button" type="button" onClick={() => toggleHistory(item)}>
                    <Clock3 size={15} /> Moderation history {expanded === item.moderation_id ? <ChevronUp size={15} /> : <ChevronDown size={15} />}
                  </button>
                  <div className="cm-actions">
                    {item.status !== "visible" && <button className="cm-button cm-button--light" onClick={() => startAction(item, "restore")} type="button">Restore</button>}
                    {item.status === "visible" && <button className="cm-button cm-button--light" onClick={() => startAction(item, "hide")} type="button">Hide</button>}
                    {item.status !== "suspended" && item.status !== "removed" && <button className="cm-button cm-button--light" onClick={() => startAction(item, "suspend")} type="button">Suspend</button>}
                    {item.status !== "removed" && <button className="cm-button cm-button--danger" onClick={() => startAction(item, "remove")} type="button">Remove</button>}
                    <button className="cm-button cm-button--green" onClick={() => startAction(item, "review")} type="button">{item.reviewed_at ? "Review again" : "Mark reviewed"}</button>
                  </div>
                </div>
                {expanded === item.moderation_id && (
                  <div className="cm-history">
                    {historyErrors[item.moderation_id] ? (
                      <div className="cm-history-error"><span>Could not load moderation history.</span><button type="button" onClick={() => loadHistory(item)}>Retry</button></div>
                    ) : history === undefined ? <span>Loading history…</span> : history.length === 0 ? <span>No moderation actions recorded.</span> : history.map((action) => (
                      <div className="cm-history-row" key={action.id}><span><b>{action.action}</b> by {action.admin_name || "Administrator"}</span><time>{formatDate(action.created_at)}</time>{action.remarks && <p>{action.remarks}</p>}</div>
                    ))}
                  </div>
                )}
              </article>
            );
          })}
        </div>
      )}

      {actionTarget && (
        <ModalDialog className="cm-overlay" aria-labelledby="cm-action-title" busy={savingAction} dismissOnBackdrop onClose={() => setActionTarget(null)}>
          <div className="cm-modal">
            <button className="cm-modal-close" onClick={() => setActionTarget(null)} aria-label="Close" type="button"><X size={19} /></button>
            <span className="cm-eyebrow"><ShieldAlert size={15} /> MODERATION ACTION</span>
            <h2 id="cm-action-title">{actionName === "review" ? "Mark this item reviewed?" : `${actionName[0].toUpperCase()}${actionName.slice(1)} this content?`}</h2>
            <div className="cm-action-context">
              <strong>{actionTarget.content?.title || "Content unavailable"}</strong>
              {actionTarget.content?.description && actionTarget.content.description !== actionTarget.content.title && <p>{actionTarget.content.description}</p>}
              <div><span>{TYPES[actionTarget.content_type]}</span><span>{actionTarget.report_count} unique reporters</span><span>{actionTarget.status}</span></div>
              {(actionTarget.reports || []).length > 0 && (
                <p><b>Reported for:</b> {[...new Set(actionTarget.reports.map((report) => REASONS[report.reason] || report.reason))].join(", ")}</p>
              )}
              <small>Content ID: {actionTarget.content_id}</small>
            </div>
            <p className="cm-action-explanation">
              {actionName === "review" && "This records that you reviewed the current reports. A new report from another user will return this item to Needs review."}
              {actionName === "hide" && "This removes the content from public Marketplace or Community views. The owner can still see their own reported content."}
              {actionName === "suspend" && "This restricts the content from public access while you investigate. You can restore it after review."}
              {actionName === "remove" && "This marks the content as removed from public access. It remains in the moderation history."}
              {actionName === "restore" && "This makes the content visible to the public again."}
            </p>
            <label className="cm-field-label" htmlFor="cm-remarks">Moderator remarks <span>optional</span></label>
            <textarea id="cm-remarks" value={remarks} onChange={(event) => setRemarks(event.target.value)} maxLength={2000} rows={4} placeholder="Add context for the moderation history" />
            <div className="cm-modal-actions"><button className="cm-button cm-button--light" onClick={() => setActionTarget(null)} disabled={savingAction} type="button">Cancel</button><button className="cm-button cm-button--green" onClick={applyAction} disabled={savingAction} type="button">{savingAction ? "Saving…" : "Confirm action"}</button></div>
          </div>
        </ModalDialog>
      )}

      {settingsOpen && settings && (
        <ModalDialog className="cm-overlay" aria-labelledby="cm-settings-title" busy={savingSettings} dismissOnBackdrop onClose={() => setSettingsOpen(false)}>
          <div className="cm-modal">
            <button className="cm-modal-close" onClick={() => setSettingsOpen(false)} aria-label="Close" type="button"><X size={19} /></button>
            <span className="cm-eyebrow"><Settings2 size={15} /> AUTOMATIC MODERATION</span>
            <h2 id="cm-settings-title">Report thresholds</h2>
            <p>Thresholds count unique reporters for each content item.</p>
            {[["high_priority_threshold", "High priority"], ["auto_hide_threshold", "Automatically hide"], ["critical_threshold", "Critical escalation"]].map(([key, label]) => (
              <label className="cm-setting-field" key={key}>{label}<input type="number" min="1" value={settings[key] ?? ""} onChange={(event) => setSettings((current) => ({ ...current, [key]: event.target.value }))} /></label>
            ))}
            <div className="cm-modal-actions"><button className="cm-button cm-button--light" onClick={() => setSettingsOpen(false)} type="button">Cancel</button><button className="cm-button cm-button--green" onClick={saveSettings} disabled={savingSettings} type="button">{savingSettings ? "Saving…" : "Save thresholds"}</button></div>
          </div>
        </ModalDialog>
      )}
    </section>
  );
}

function Stat({ icon, label, value, tone = "green" }) {
  return <div className={`cm-stat cm-stat--${tone}`}><span>{icon}</span><div><strong>{value}</strong><small>{label}</small></div></div>;
}

const styles = `
  .cm-account-dialog{box-sizing:border-box;width:min(calc(100% - 32px),470px)}.cm-account-dialog::backdrop{background:#10201888}.cm-account-dialog fieldset{border:0;padding:0;margin:0 0 16px;min-width:0}.cm-account-dialog label{display:grid;gap:6px;margin:12px 0;font-weight:600}.cm-account-dialog select{font:inherit;padding:8px;border:1px solid #d4ddd5;border-radius:8px}.cm-account-dialog :focus-visible{outline:2px solid #1f7a3f;outline-offset:2px}
  .cm-page{--cm-green:#14532d;--cm-green2:#1f7a3f;--cm-ink:#17251d;--cm-muted:#718078;--cm-line:#e4ebe5;--cm-surface:#fff;color:var(--cm-ink);padding:8px 14px 28px;max-width:1440px;margin:0 auto;font-family:Inter,system-ui,sans-serif}
  .cm-heading{display:flex;justify-content:space-between;align-items:flex-end;gap:24px;margin:0 0 24px}.cm-eyebrow{display:flex;align-items:center;gap:7px;color:var(--cm-green2);font-size:12px;font-weight:800;letter-spacing:.11em}.cm-heading h2{font-size:30px;letter-spacing:-.04em;margin:8px 0 5px}.cm-heading p{margin:0;color:var(--cm-muted);font-size:14px}.cm-heading-actions{display:flex;gap:9px;flex-shrink:0}
  .cm-button{min-height:38px;border:1px solid transparent;border-radius:10px;padding:0 13px;display:inline-flex;align-items:center;justify-content:center;gap:7px;font-size:12px;font-weight:750;cursor:pointer;transition:.16s}.cm-button:disabled{opacity:.6;cursor:wait}.cm-button--green{color:white;background:var(--cm-green)}.cm-button--green:hover{background:#0c4222}.cm-button--light{background:white;color:#33443a;border-color:var(--cm-line)}.cm-button--light:hover{background:#f5f8f5}.cm-button--danger{color:#a62e28;background:#fff;border-color:#f2d2cf}.cm-button--danger:hover{background:#fff3f2}
  .cm-stats{display:grid;grid-template-columns:repeat(4,minmax(0,1fr));gap:12px;margin:0 0 17px}.cm-stat{display:flex;align-items:center;gap:12px;border:1px solid var(--cm-line);background:#fff;border-radius:14px;padding:15px 16px;box-shadow:0 5px 18px #1f39240a}.cm-stat>span{width:37px;height:37px;display:grid;place-items:center;border-radius:11px;color:#18733b;background:#e9f5ec}.cm-stat--amber>span{color:#a96708;background:#fff3dc}.cm-stat--red>span{color:#b53c36;background:#fff0ef}.cm-stat--slate>span{color:#526577;background:#eef2f5}.cm-stat div{display:grid;gap:2px}.cm-stat strong{font-size:21px;line-height:1.1}.cm-stat small{color:var(--cm-muted);font-size:12px;font-weight:650}
  .cm-review-queues{display:flex;gap:5px;overflow-x:auto;margin:0 0 12px;padding:4px;border:1px solid var(--cm-line);border-radius:12px;background:#ffffffc9}.cm-review-queues button{display:inline-flex;align-items:center;gap:8px;min-height:34px;padding:0 12px;border:1px solid transparent;border-radius:8px;background:transparent;color:#66746b;font:inherit;font-size:12px;font-weight:700;white-space:nowrap;cursor:pointer}.cm-review-queues button:hover{background:#f3f7f3}.cm-review-queues button.is-active{border-color:#d7e8da;background:#edf6ef;color:#205e34}.cm-review-queues button span{display:inline-grid;min-width:19px;height:19px;place-items:center;padding:0 5px;border-radius:99px;background:#e7ece8;color:#506056;font-size:12px}.cm-review-queues button.is-active span{background:#d8eadc;color:#205e34}.cm-review-queues button:focus-visible{outline:3px solid #9ac9a5;outline-offset:1px}
  .cm-toolbar{display:flex;gap:9px;margin:0 0 15px;padding:11px;background:#ffffffd9;border:1px solid var(--cm-line);border-radius:14px}.cm-toolbar select,.cm-search{height:40px;border:1px solid var(--cm-line);background:#fff;border-radius:9px;color:#38473e;font-size:12px}.cm-toolbar select{padding:0 12px;min-width:135px}.cm-search{display:flex;align-items:center;gap:8px;padding:0 11px;flex:1;color:var(--cm-muted)}.cm-search input{border:0;outline:0;width:100%;font:inherit;color:var(--cm-ink);background:transparent}
  .cm-list{display:grid;gap:13px}.cm-card{border:1px solid var(--cm-line);background:white;border-radius:15px;padding:16px 18px;box-shadow:0 6px 20px #1f392408}.cm-card-top,.cm-content-type,.cm-badges,.cm-card-meta,.cm-card-footer,.cm-actions{display:flex;align-items:center}.cm-card-top{justify-content:space-between;gap:15px}.cm-content-type{gap:10px;min-width:0}.cm-type-icon{width:39px;height:39px;display:grid;place-items:center;border-radius:12px;color:#197340;background:#e9f5ec}.cm-type-icon--community{color:#475a9a;background:#eff1fb}.cm-content-type strong{display:block;font-size:13px}.cm-content-type small{display:block;color:var(--cm-muted);font-size:12px;margin-top:3px}.cm-badges{gap:7px}.cm-badge{padding:5px 9px;border-radius:99px;text-transform:capitalize;font-size:12px;font-weight:800;background:#f0f3f1;color:#607067}.cm-badge--high{background:#fff3dc;color:#9b6007}.cm-badge--critical{background:#fff0ef;color:#ad3933}.cm-badge--normal{background:#eaf4ec;color:#367047}.cm-badge--status-hidden,.cm-badge--status-suspended{background:#fff3dc;color:#98620f}.cm-badge--status-removed{background:#fcebea;color:#a23732}.cm-badge--status-visible{background:#eaf4ec;color:#367047}
  .cm-badge--needs-review{background:#fff0e9;color:#9c4328}.cm-badge--reviewed{background:#eaf3fb;color:#316287}
  .cm-content-preview{padding:15px 0 12px 49px}.cm-content-preview h2{font-size:16px;margin:0 0 5px;line-height:1.35}.cm-content-preview p{margin:0 0 7px;color:#536259;font-size:13px;line-height:1.5;white-space:pre-wrap;overflow-wrap:anywhere}.cm-content-preview small{color:var(--cm-muted);font-size:12px}.cm-card-meta{gap:19px;padding:0 0 13px 49px;color:var(--cm-muted);font-size:12px}.cm-card-meta span{display:inline-flex;align-items:center;gap:6px}.cm-card-meta svg{color:#32824c}
  .cm-report-list{padding:12px 13px;background:#f8faf8;border:1px solid #edf1ed;border-radius:11px}.cm-section-label{display:flex;align-items:center;gap:7px;margin:0 0 7px;color:var(--cm-muted);font-size:12px;font-weight:850;letter-spacing:.1em}.cm-report-row{display:flex;justify-content:space-between;gap:18px;padding:9px 0;border-top:1px solid #e9eeea}.cm-report-row strong{font-size:12px}.cm-report-row p{font-size:12px;line-height:1.4;color:#5c6a61;margin:3px 0 0;white-space:pre-wrap;overflow-wrap:anywhere}.cm-report-row time,.cm-history-row time{font-size:12px;color:var(--cm-muted);white-space:nowrap}.cm-card-footer{justify-content:space-between;gap:14px;margin-top:12px}.cm-text-button{border:0;padding:7px 0;background:none;display:inline-flex;align-items:center;gap:6px;color:#53665a;font-size:12px;font-weight:700;cursor:pointer}.cm-actions{gap:7px;flex-wrap:wrap;justify-content:flex-end}.cm-actions .cm-button{min-height:32px;padding:0 10px;font-size:12px}.cm-history{margin-top:11px;padding:11px 13px;border-left:2px solid #8bbd96;background:#f8faf8;border-radius:0 8px 8px 0;color:#65736a;font-size:12px}.cm-history-row{padding:7px 0;border-bottom:1px solid #e8eee9}.cm-history-row:last-child{border:0}.cm-history-row>span{display:inline-block;margin-right:10px}.cm-history-row p{margin:4px 0 0;color:#47554c;white-space:pre-wrap}
  .cm-state{min-height:230px;display:flex;flex-direction:column;align-items:center;justify-content:center;gap:10px;color:var(--cm-muted);background:#ffffffd9;border:1px solid var(--cm-line);border-radius:14px;font-size:13px}.cm-state svg{color:#34834c}.cm-state--error{color:#9f3935}.cm-state--error svg{color:#b53c36}.cm-notice{display:flex;justify-content:space-between;align-items:center;gap:10px;margin:-8px 0 15px;padding:10px 12px;border-radius:9px;background:#edf7ef;color:#245d35;font-size:12px}.cm-notice button{border:0;background:none;color:inherit;cursor:pointer}.cm-spin{animation:cm-rotate 1s linear infinite}@keyframes cm-rotate{to{transform:rotate(360deg)}}
  .cm-history-error{display:flex;align-items:center;justify-content:space-between;gap:12px}.cm-history-error button{border:0;background:none;color:#1f6a39;font:inherit;font-size:12px;font-weight:750;cursor:pointer}
  .cm-overlay{position:fixed;inset:0;z-index:200;display:grid;place-items:center;padding:20px;background:#10201888;backdrop-filter:blur(3px)}.cm-modal{position:relative;width:min(100%,470px);padding:25px;border:1px solid #e1e9e2;border-radius:17px;background:#fff;box-shadow:0 24px 80px #10201840}.cm-modal-close{position:absolute;right:14px;top:14px;border:0;background:transparent;color:var(--cm-muted);cursor:pointer}.cm-modal h2{font-size:21px;letter-spacing:-.03em;margin:10px 0 7px}.cm-modal>p{font-size:12px;color:var(--cm-muted);line-height:1.5;margin:0 0 17px}.cm-field-label{display:block;margin:14px 0 7px;font-size:12px;font-weight:750}.cm-field-label span{color:var(--cm-muted);font-weight:500}.cm-modal textarea{box-sizing:border-box;width:100%;resize:vertical;border:1px solid var(--cm-line);border-radius:9px;padding:10px;font:inherit;font-size:12px;outline-color:#4d9a60}.cm-modal-actions{display:flex;justify-content:flex-end;gap:8px;margin-top:16px}.cm-setting-field{display:flex;justify-content:space-between;align-items:center;gap:12px;padding:10px 0;border-bottom:1px solid #edf1ed;color:#45544a;font-size:12px;font-weight:650}.cm-setting-field input{width:90px;border:1px solid var(--cm-line);border-radius:8px;padding:8px 9px;font:inherit;color:#26372b}
  .cm-modal{max-height:90vh;overflow-y:auto}.cm-modal .cm-action-explanation{margin:0 0 15px;padding-left:10px;border-left:2px solid #9abd9f;color:#5a6a60;font-size:12px}.cm-action-context{margin:0 0 12px;padding:13px;border:1px solid #e4ebe5;border-radius:11px;background:#f7faf7}.cm-action-context>strong{display:block;color:#263a2d;font-size:14px}.cm-action-context>p{margin:6px 0;color:#5d6c62;font-size:12px;line-height:1.5;white-space:pre-wrap;overflow-wrap:anywhere}.cm-action-context>div{display:flex;flex-wrap:wrap;gap:6px;margin:9px 0}.cm-action-context>div span{padding:4px 7px;border-radius:99px;background:#e8efe9;color:#53645a;font-size:12px;font-weight:700;text-transform:capitalize}.cm-action-context>small{color:var(--cm-muted);font-size:12px;overflow-wrap:anywhere}
  @media(max-width:820px){.cm-heading{align-items:flex-start;flex-direction:column}.cm-stats{grid-template-columns:repeat(2,minmax(0,1fr))}.cm-toolbar{flex-wrap:wrap}.cm-search{flex-basis:100%}.cm-toolbar select{flex:1;min-width:0}.cm-card-footer{align-items:flex-start;flex-direction:column}.cm-actions{justify-content:flex-start}}
  @media(max-width:520px){.cm-page{padding:2px 0 22px}.cm-heading h2{font-size:25px}.cm-heading-actions{width:100%}.cm-heading-actions .cm-button{flex:1}.cm-stats{gap:8px}.cm-stat{padding:12px 10px;gap:8px}.cm-stat>span{width:32px;height:32px}.cm-stat strong{font-size:18px}.cm-stat small{font-size:12px}.cm-card{padding:13px}.cm-badges{align-items:flex-end;flex-direction:column}.cm-content-preview,.cm-card-meta{padding-left:0}.cm-report-row{flex-direction:column;gap:5px}.cm-toolbar select{font-size:12px;padding:0 8px}}
`;

export default function ContentModeration() {
  const [accounts, setAccounts] = useState(
    () => new URLSearchParams(window.location.search).get("queue") === "accounts",
  );
  return (
    <>
      <style>{styles}</style>
      <nav className="cm-page cm-actions" aria-label="Moderation queues">
        <button className={`cm-button cm-button--${accounts ? "light" : "green"}`} aria-pressed={!accounts} onClick={() => setAccounts(false)}>Content reports</button>
        <button className={`cm-button cm-button--${accounts ? "green" : "light"}`} aria-pressed={accounts} onClick={() => setAccounts(true)}>Account reports</button>
      </nav>
      {accounts ? <AccountReportQueue api={API} authConfig={authConfig} /> : <ContentReports />}
    </>
  );
}
