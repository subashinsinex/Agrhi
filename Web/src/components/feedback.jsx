import { RecordViewBar, useRecordView } from "./admin/RecordView";
import React, { useCallback, useEffect, useMemo, useState } from "react";
import {
  AlertCircle,
  Check,
  CheckCircle2,
  Clock3,
  MailOpen,
  MessageSquareText,
  RefreshCw,
  Search,
  Send,
  ShieldAlert,
  Trash2,
  UserRound,
  X,
} from "lucide-react";
import { axiosInstance } from "../api/login";
import { SERVER_ADDR } from "../constant";
import "./feedback.css";
import ModalDialog from "./ModalDialog";

const apiBase = `${SERVER_ADDR}/api/feedback`;
const STATUS_OPTIONS = ["not viewed", "viewed", "responsed", "solved"];
const STATUS_LABELS = {
  "not viewed": "Needs review",
  not_viewed: "Needs review",
  viewed: "In progress",
  responsed: "Replied",
  solved: "Resolved",
};

function moderationReference(message = "") {
  if (!message.startsWith("Moderation review request")) return null;
  const type = message.match(/^Content type:\s*(.+)$/m)?.[1]?.trim();
  const id = message.match(/^Content ID:\s*(.+)$/m)?.[1]?.trim();
  const ownerMessage = message.split("\n\n").slice(1).join("\n\n").trim();
  return { type, id, ownerMessage };
}

function formatDate(value) {
  if (!value) return "Date unavailable";
  const date = new Date(value);
  if (Number.isNaN(date.getTime())) return "Date unavailable";
  return new Intl.DateTimeFormat(undefined, {
    dateStyle: "medium",
    timeStyle: "short",
  }).format(date);
}

function Feedback() {
  const [view, setView] = useRecordView("feedback", "list");
  const [feedbacks, setFeedbacks] = useState([]);
  const [search, setSearch] = useState("");
  const [filter, setFilter] = useState("all");
  const [loading, setLoading] = useState(true);
  const [loadError, setLoadError] = useState("");
  const [selected, setSelected] = useState(null);
  const [reply, setReply] = useState("");
  const [status, setStatus] = useState("not viewed");
  const [saving, setSaving] = useState(false);
  const [deleting, setDeleting] = useState(null);
  const [toast, setToast] = useState(null);

  const accessToken = localStorage.getItem("access_token");
  const auth = { headers: { Authorization: `Bearer ${accessToken}` } };

  const notify = useCallback((text, type = "success") => {
    setToast({ text, type });
    window.setTimeout(() => setToast(null), 4000);
  }, []);

  const fetchFeedbacks = useCallback(async () => {
    setLoading(true);
    setLoadError("");
    try {
      const response = await axiosInstance.get(`${apiBase}/getfeedback`, {
        headers: { Authorization: `Bearer ${accessToken}` },
      });
      setFeedbacks(Array.isArray(response.data) ? response.data : []);
    } catch (error) {
      setLoadError(error.response?.data?.message || "Could not load feedback. Check your connection and try again.");
    } finally {
      setLoading(false);
    }
  }, [accessToken]);

  useEffect(() => {
    fetchFeedbacks();
  }, [fetchFeedbacks]);

  const stats = useMemo(() => ({
    total: feedbacks.length,
    pending: feedbacks.filter((item) => ["not viewed", "not_viewed"].includes(item.status)).length,
    issues: feedbacks.filter((item) => item.isproblem).length,
    solved: feedbacks.filter((item) => item.status === "solved").length,
  }), [feedbacks]);

  const filteredFeedbacks = useMemo(() => {
    const needle = search.trim().toLowerCase();
    return feedbacks.filter((item) => {
      const moderation = moderationReference(item.message);
      const matchesFilter = filter === "all"
        || (filter === "pending" && ["not viewed", "not_viewed"].includes(item.status))
        || (filter === "issues" && item.isproblem)
        || (filter === "solved" && item.status === "solved")
        || (filter === "replied" && item.status === "responsed");
      const searchable = [
        item.message,
        item.reply,
        item.user_name,
        item.user_id,
        moderation?.type,
        moderation?.id,
        moderation?.ownerMessage,
      ].filter(Boolean).join(" ").toLowerCase();
      return matchesFilter && (!needle || searchable.includes(needle));
    });
  }, [feedbacks, filter, search]);

  const openFeedback = (item) => {
    setSelected(item);
    setReply(item.reply || "");
    setStatus(STATUS_OPTIONS.includes(item.status) ? item.status : "not viewed");
  };

  const saveReply = async (event) => {
    event.preventDefault();
    if (!selected || saving) return;
    setSaving(true);
    try {
      await axiosInstance.put(`${apiBase}/reply/${selected.id}`, { reply: reply.trim() }, auth);
      if (status !== "responsed") {
        await axiosInstance.put(`${apiBase}/status/${selected.id}`, { status }, auth);
      }
      notify("Reply and status saved.");
      setSelected(null);
      await fetchFeedbacks();
    } catch (error) {
      notify(error.response?.data?.message || "Could not save the reply. Please retry.", "error");
    } finally {
      setSaving(false);
    }
  };

  const deleteFeedback = async () => {
    if (!deleting) return;
    try {
      await axiosInstance.delete(`${apiBase}/delete/${deleting.id}`, auth);
      setFeedbacks((items) => items.filter((item) => item.id !== deleting.id));
      if (selected?.id === deleting.id) setSelected(null);
      notify("Feedback deleted.");
    } catch (error) {
      notify(error.response?.data?.message || "Could not delete this feedback.", "error");
    } finally {
      setDeleting(null);
    }
  };

  const toastMessage = toast && <div className={`feedback-toast ${toast.type === "error" ? "error" : ""}`} role="status">{toast.type === "error" ? <AlertCircle size={17} /> : <CheckCircle2 size={17} />}{toast.text}</div>;

  return (
    <section className="feedback-page">
      <header className="feedback-header">
        <div>
          <p className="feedback-eyebrow">ADMIN SUPPORT INBOX</p>
          <h1>Feedback & requests</h1>
          <p className="feedback-description">Review user messages, reply to support requests, and track resolution.</p>
        </div>
        <button className="feedback-refresh" type="button" aria-label="Refresh feedback" onClick={fetchFeedbacks} disabled={loading}>
          <RefreshCw size={17} className={loading ? "feedback-spin" : ""} />
          Refresh
        </button>
      </header>

      <section className="feedback-stats" aria-label="Feedback overview">
        <button className={`feedback-stat ${filter === "all" ? "is-active" : ""}`} onClick={() => setFilter("all")}>
          <span className="feedback-stat-icon green"><MessageSquareText size={18} /></span>
          <span><small>Total messages</small><strong>{stats.total}</strong></span>
        </button>
        <button className={`feedback-stat ${filter === "pending" ? "is-active" : ""}`} onClick={() => setFilter("pending")}>
          <span className="feedback-stat-icon amber"><Clock3 size={18} /></span>
          <span><small>Needs review</small><strong>{stats.pending}</strong></span>
        </button>
        <button className={`feedback-stat ${filter === "issues" ? "is-active" : ""}`} onClick={() => setFilter("issues")}>
          <span className="feedback-stat-icon red"><ShieldAlert size={18} /></span>
          <span><small>Issues & requests</small><strong>{stats.issues}</strong></span>
        </button>
        <button className={`feedback-stat ${filter === "solved" ? "is-active" : ""}`} onClick={() => setFilter("solved")}>
          <span className="feedback-stat-icon blue"><CheckCircle2 size={18} /></span>
          <span><small>Resolved</small><strong>{stats.solved}</strong></span>
        </button>
      </section>

      <section className="feedback-toolbar">
        <div className="feedback-search">
          <Search size={18} />
          <input
            value={search}
            onChange={(event) => setSearch(event.target.value)}
            placeholder="Search messages, names, or content IDs"
            aria-label="Search feedback"
          />
          {search && <button type="button" aria-label="Clear search" onClick={() => setSearch("")}><X size={16} /></button>}
        </div>
        <nav className="feedback-filters" aria-label="Filter messages">
          {[["all", "All"], ["pending", "Needs review"], ["replied", "Replied"], ["solved", "Resolved"], ["issues", "Issues"]].map(([value, label]) => (
            <button key={value} type="button" className={filter === value ? "is-active" : ""} onClick={() => setFilter(value)}>{label}</button>
          ))}
        </nav>
      </section>

      <RecordViewBar title="Inbox messages" count={loading ? undefined : filteredFeedbacks.length} view={view} onChange={setView} />
      {loading ? (
        <div className="feedback-state"><RefreshCw className="feedback-spin" size={26} /><span>Loading feedback…</span></div>
      ) : loadError ? (
        <div className="feedback-state feedback-state-error">
          <AlertCircle size={24} /><p>{loadError}</p>
          <button className="feedback-button secondary" onClick={fetchFeedbacks}>Try again</button>
        </div>
      ) : filteredFeedbacks.length === 0 ? (
        <div className="feedback-state feedback-empty">
          <MailOpen size={30} />
          <strong>{feedbacks.length ? "No matching messages" : "Your inbox is clear"}</strong>
          <span>{feedbacks.length ? "Change the search or filter to see more messages." : "New feedback and review requests will appear here."}</span>
          {filter !== "all" && <button className="feedback-button secondary" onClick={() => setFilter("all")}>Show all messages</button>}
        </div>
      ) : (
        <section className="feedback-list admin-records" data-view={view} aria-label="Feedback messages">
          {filteredFeedbacks.map((item) => {
            const moderation = moderationReference(item.message);
            const displayMessage = moderation?.ownerMessage || item.message;
            const statusKey = item.status === "not_viewed" ? "not viewed" : item.status;
            return (
              <article key={item.id} className="feedback-row" onClick={() => openFeedback(item)}>
                <div className="feedback-row-icon">{moderation ? <ShieldAlert size={19} /> : <MessageSquareText size={19} />}</div>
                <div className="feedback-row-main">
                  <div className="feedback-row-topline">
                    <div className="feedback-sender"><UserRound size={15} />{item.user_name || `User ${String(item.user_id || "").slice(0, 8)}`}</div>
                    <span className={`feedback-badge status-${statusKey.replaceAll(" ", "-")}`}>{STATUS_LABELS[item.status] || item.status || "New"}</span>
                    {moderation && <span className="feedback-badge moderation-badge">Moderation review</span>}
                    {item.isproblem && <span className="feedback-badge issue-badge">Issue</span>}
                  </div>
                  {moderation && <div className="feedback-reference">{moderation.type || "Content"}{moderation.id ? ` · ${moderation.id}` : ""}</div>}
                  <p className="feedback-message-preview">{displayMessage || "No message provided"}</p>
                  <div className="feedback-row-meta">{formatDate(item.created_at)}{item.reply ? <><span>·</span><Check size={14} /> Reply sent</> : <><span>·</span>Awaiting reply</>}</div>
                </div>
                <div className="feedback-row-actions" onClick={(event) => event.stopPropagation()}>
                  <button className="feedback-button primary" type="button" onClick={() => openFeedback(item)}><Send size={15} />{item.reply ? "View / reply" : "Reply"}</button>
                  <button className="feedback-icon-button danger" type="button" aria-label="Delete feedback" title="Delete feedback" onClick={() => setDeleting(item)}><Trash2 size={17} /></button>
                </div>
              </article>
            );
          })}
        </section>
      )}

      {selected && (
        <ModalDialog className="feedback-overlay" aria-labelledby="feedback-dialog-title" dismissOnBackdrop onClose={() => setSelected(null)}>
          <section className="feedback-dialog">
            <header className="feedback-dialog-header">
              <div><p className="feedback-eyebrow">MESSAGE DETAILS</p><h2 id="feedback-dialog-title">{moderationReference(selected.message) ? "Moderation review request" : "User feedback"}</h2></div>
              <button className="feedback-icon-button" aria-label="Close" onClick={() => setSelected(null)}><X size={20} /></button>
            </header>
            <div className="feedback-dialog-content">
              <div className="feedback-detail-meta">
                <span><UserRound size={15} />{selected.user_name || `User ${selected.user_id}`}</span>
                <span><Clock3 size={15} />{formatDate(selected.created_at)}</span>
                <span className={`feedback-badge status-${(selected.status === "not_viewed" ? "not viewed" : selected.status || "").replaceAll(" ", "-")}`}>{STATUS_LABELS[selected.status] || selected.status || "New"}</span>
              </div>
              {moderationReference(selected.message) ? (
                <div className="feedback-content-box moderation-content-box">
                  <strong>Content reference</strong>
                  <span>{moderationReference(selected.message).type || "Content"} · {moderationReference(selected.message).id || "ID unavailable"}</span>
                  <p>{moderationReference(selected.message).ownerMessage || "The owner requested more information or a review."}</p>
                </div>
              ) : (
                <div className="feedback-content-box"><strong>Message</strong><p>{selected.message || "No message provided"}</p></div>
              )}
              {selected.reply && <div className="feedback-content-box previous-reply"><strong>Previous reply</strong><p>{selected.reply}</p></div>}
              <form onSubmit={saveReply}>
                <label className="feedback-field-label" htmlFor="feedback-reply">Your reply</label>
                <textarea id="feedback-reply" value={reply} onChange={(event) => setReply(event.target.value)} rows={5} maxLength={4000} placeholder="Write a helpful response for the user…" />
                <div className="feedback-reply-footer">
                  <label className="feedback-field-label" htmlFor="feedback-status">Status</label>
                  <select id="feedback-status" value={status} onChange={(event) => setStatus(event.target.value)}>
                    {STATUS_OPTIONS.map((option) => <option key={option} value={option}>{STATUS_LABELS[option]}</option>)}
                  </select>
                </div>
                <div className="feedback-dialog-actions">
                  <button type="button" className="feedback-button secondary" onClick={() => setSelected(null)}>Cancel</button>
                  <button type="submit" className="feedback-button primary" disabled={saving}>
                    {saving ? <RefreshCw size={16} className="feedback-spin" /> : <Send size={16} />}
                    {saving ? "Saving…" : "Save & send reply"}
                  </button>
                </div>
              </form>
            </div>
          </section>
          {toastMessage}
        </ModalDialog>
      )}

      {deleting && (
        <ModalDialog className="feedback-overlay" role="alertdialog" aria-labelledby="delete-feedback-title" dismissOnBackdrop onClose={() => setDeleting(null)}>
          <section className="feedback-confirm">
            <span className="feedback-confirm-icon"><Trash2 size={22} /></span>
            <h2 id="delete-feedback-title">Delete this message?</h2>
            <p>This will permanently remove the feedback and its reply history.</p>
            <div className="feedback-dialog-actions">
              <button className="feedback-button secondary" onClick={() => setDeleting(null)}>Cancel</button>
              <button className="feedback-button delete" onClick={deleteFeedback}>Delete message</button>
            </div>
          </section>
          {toastMessage}
        </ModalDialog>
      )}

      {/* An open dialog covers the page, so the toast moves inside it. */}
      {!selected && !deleting && toastMessage}
    </section>
  );
}

export default Feedback;
