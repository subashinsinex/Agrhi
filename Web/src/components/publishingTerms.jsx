import React, { useCallback, useEffect, useRef, useState } from "react";
import { axiosInstance } from "../api/login";

const httpsUrl = (value) => {
  try {
    const url = new URL(value);
    return url.protocol === "https:" && !url.username && !url.password;
  } catch {
    return false;
  }
};

const currentSession = () =>
  localStorage.getItem("refresh_token") || localStorage.getItem("access_token");

const auth = () => ({
  Authorization: `Bearer ${localStorage.getItem("access_token")}`,
});

export function usePublishingTerms() {
  const [review, setReview] = useState(null);
  const pending = useRef(null);

  const finish = useCallback((accepted) => {
    const request = pending.current;
    pending.current = null;
    setReview(null);
    request?.resolve(accepted);
  }, []);

  useEffect(() => () => {
    pending.current?.resolve(false);
    pending.current = null;
  }, []);

  const publish = useCallback(async (method, url, data, config) => {
    const session = currentSession();
    const sessionIsCurrent = () => currentSession() === session;
    const send = async () => {
      const response = await axiosInstance.request({
        ...config, method, url, data, sessionIsCurrent,
        headers: { ...config?.headers, ...auth() },
      });
      if (!sessionIsCurrent()) throw new Error("The session changed.");
      return response;
    };
    try {
      return await send();
    } catch (error) {
      const result = error.response?.data;
      const policy = result?.policy;
      if (!session || !sessionIsCurrent() ||
          error.response?.status !== 428 || result?.code !== "TERMS_ACCEPTANCE_REQUIRED" ||
          policy?.policyId !== "ugc_terms" || typeof policy.version !== "string" ||
          !httpsUrl(policy.termsUrl) || !httpsUrl(policy.guidelinesUrl) || pending.current) {
        throw error;
      }
      const accepted = await new Promise((resolve) => {
        const request = { policy, session, resolve };
        pending.current = request;
        setReview(request);
      });
      if (!accepted || !sessionIsCurrent()) throw error;
      return send();
    }
  }, []);

  return { publish, termsDialog: review && <PublishingTermsDialog review={review} finish={finish} /> };
}

function PublishingTermsDialog({ review, finish }) {
  const dialog = useRef(null);
  const [accepted, setAccepted] = useState(false);
  const [saving, setSaving] = useState(false);
  const [error, setError] = useState("");
  const { policy, session } = review;

  useEffect(() => {
    const element = dialog.current;
    element.showModal();
    return () => element.close();
  }, []);

  async function submit(event) {
    event.preventDefault();
    if (!accepted || saving) return;
    if (currentSession() !== session) {
      finish(false);
      return;
    }
    setSaving(true);
    setError("");
    try {
      const result = await axiosInstance.post("/api/terms/accept", {
        policyId: policy.policyId, version: policy.version, accepted: true,
      }, { headers: auth(), sessionIsCurrent: () => currentSession() === session });
      if (result.data?.accepted !== true) throw new Error("Acceptance was not confirmed.");
      finish(currentSession() === session);
    } catch {
      setError("Acceptance could not be recorded. Try again or return to your draft.");
      setSaving(false);
    }
  }

  return (
    <dialog
      ref={dialog}
      aria-labelledby="publishing-terms-title"
      onCancel={(event) => { event.preventDefault(); if (!saving) finish(false); }}
      className="m-auto max-h-[90vh] w-[calc(100%-2rem)] max-w-md overflow-y-auto rounded-xl bg-white p-6 text-slate-900 shadow-xl backdrop:bg-slate-900/50"
    >
      <form onSubmit={submit} className="space-y-4">
        <h2 id="publishing-terms-title" className="text-xl font-semibold">Terms of Use</h2>
        <p>Review the publishing rules before sharing content on AGRHI.</p>
        <p className="text-sm text-slate-600">{policy.version}</p>
        <div className="flex flex-wrap gap-4">
          <a className="text-green-800 underline" href={policy.termsUrl} target="_blank" rel="noreferrer">Terms of Use</a>
          <a className="text-green-800 underline" href={policy.guidelinesUrl} target="_blank" rel="noreferrer">Community Guidelines</a>
        </div>
        <label className="flex min-h-11 items-center gap-3">
          <input type="checkbox" checked={accepted} disabled={saving} onChange={(event) => setAccepted(event.target.checked)} />
          I accept these Terms of Use
        </label>
        {error && <p role="alert" className="text-red-800">{error}</p>}
        <div className="flex flex-wrap justify-end gap-3">
          <button type="button" className="min-h-11 px-3" disabled={saving} onClick={() => finish(false)}>Cancel</button>
          <button type="submit" disabled={!accepted || saving} className="min-h-11 rounded-lg bg-green-800 px-4 text-white disabled:opacity-50">
            {saving ? "Saving…" : "Accept and continue"}
          </button>
        </div>
      </form>
    </dialog>
  );
}
