import { useEffect, useRef, useState } from "react";
import { Check, Database, ShieldCheck, Trash2 } from "lucide-react";
import { SERVER_ADDR } from "../constant";
import { DELETE_ACCOUNT_PATH } from "../data/publicPages";
import usePageMetadata from "../hooks/usePageMetadata";
import { AccountIntro, AccountNavigation, AccountSupport } from "./public/AccountPage";

const deletionSteps = [
  ["Submit request", "Enter the email address associated with your AGRHI account."],
  ["Verify ownership", "Enter the code sent to the registered inbox, then confirm deletion."],
  ["Account deletion", "You have seven days after confirming to cancel before processing can start."],
];

const deletedData = [
  "AGRHI user account",
  "Name and profile information",
  "Registered email address",
  "Registered phone number",
  "Farm and account-related personal information",
  "Other personal information associated with your account",
];

const receiptKey = "agrhi.deletion.receipt";
const deletionApi = "/api/account-deletion";
const requestLabels = {
  queued: "Queued.",
  processing: "Processing. Account deletion has started.",
  cleanup: "Cleaning up. The account has been removed and file cleanup is in progress.",
  completed: "Completed. Your account deletion request has been fulfilled.",
  canceled: "Canceled. This request will no longer be processed.",
};

function savedReceipt() {
  try {
    const value = window.sessionStorage.getItem(receiptKey);
    return /^[a-f0-9]{64}$/.test(value || "") ? value : "";
  } catch {
    return "";
  }
}

export default function DeleteAccount() {
  usePageMetadata({
    title: "Delete AGRHI Account — Account and Data Request",
    description: "Request deletion of your AGRHI account and associated personal information through the Farmlead account portal.",
    path: DELETE_ACCOUNT_PATH,
  });

  const [email, setEmail] = useState("");
  const [loading, setLoading] = useState(false);
  const [receipt, setReceipt] = useState(savedReceipt);
  const [step, setStep] = useState(receipt ? "status" : "start");
  const [otp, setOtp] = useState("");
  const [grant, setGrant] = useState("");
  const [confirmed, setConfirmed] = useState(false);
  const [resendSeconds, setResendSeconds] = useState(0);
  const [request, setRequest] = useState(null);
  const [status, setStatus] = useState({
    type: "",
    message: "",
  });
  const activeField = useRef(null);
  const previousStep = useRef(step);

  useEffect(() => {
    if (previousStep.current === step) return;
    previousStep.current = step;
    activeField.current?.focus();
  }, [step]);

  useEffect(() => {
    if (step !== "verify" || resendSeconds === 0) return;
    const timer = window.setTimeout(() => setResendSeconds((seconds) => seconds - 1), 1000);
    return () => window.clearTimeout(timer);
  }, [step, resendSeconds]);

  async function post(url, body) {
    const response = await fetch(`${SERVER_ADDR || ""}${url}`, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      cache: "no-store",
      credentials: "omit",
      redirect: "error",
      body: JSON.stringify(body),
    });
    const data = await response.json().catch(() => null);
    if (!response.ok || data?.success !== true) {
      throw new Error(data?.message || "Unable to complete this step. Please try again.");
    }
    return data;
  }

  async function sendCode() {
    const data = await post("/api/users/delete-account-request", { email: email.trim() });
    setOtp("");
    setResendSeconds(data.cooldownSeconds || 60);
    setStatus({ type: "success", message: data.message });
    setStep("verify");
  }

  async function resendCode() {
    setLoading(true);
    setStatus({ type: "", message: "" });
    try {
      await sendCode();
      activeField.current?.focus();
    } catch (error) {
      setStatus({ type: "error", message: error.message });
    } finally {
      setLoading(false);
    }
  }

  const handleSubmit = async (e) => {
    e.preventDefault();
    if (loading) return;

    setStatus({
      type: "",
      message: "",
    });

    try {
      setLoading(true);

      if (step === "start") {
        await sendCode();
      } else if (step === "verify") {
        const data = await post(`${deletionApi}/public/verify`, { email: email.trim(), otp });
        setGrant(data.verificationToken);
        setOtp("");
        setConfirmed(false);
        setStep("confirm");
      } else if (step === "confirm") {
        const data = await post(`${deletionApi}/public/confirm`, { verificationToken: grant, confirmed });
        try {
          window.sessionStorage.setItem(receiptKey, data.receipt);
        } catch {
          // The receipt can still be copied when browser storage is unavailable.
        }
        setReceipt(data.receipt);
        setRequest(data);
        setGrant("");
        setEmail("");
        setStep("status");
        setStatus({ type: "success", message: "Your verified deletion request was accepted." });
      } else {
        setRequest(await post(`${deletionApi}/status`, { receipt: receipt.trim() }));
      }
    } catch (error) {
      setStatus({
        type: "error",
        message:
          error.message ||
          "Something went wrong while submitting your request.",
      });
    } finally {
      setLoading(false);
    }
  };

  async function cancel() {
    if (loading) return;
    setLoading(true);
    setStatus({ type: "", message: "" });
    try {
      setRequest(await post(`${deletionApi}/cancel`, { receipt: receipt.trim() }));
      setStatus({ type: "success", message: "Your request was canceled." });
    } catch (error) {
      setStatus({ type: "error", message: error.message });
      try {
        setRequest(await post(`${deletionApi}/status`, { receipt: receipt.trim() }));
      } catch {
        setRequest(null);
      }
    } finally {
      setLoading(false);
    }
  }

  const activeStage = { start: 0, verify: 1, confirm: 1, status: request ? 2 : -1 }[step];
  const cancelUntil = request?.cancelUntil && new Date(request.cancelUntil);
  const cancellationDate = cancelUntil && !Number.isNaN(cancelUntil.getTime())
    ? cancelUntil.toLocaleString(undefined, { dateStyle: "medium", timeStyle: "short" })
    : null;

  return (
    <>
      <AccountNavigation />
      <article className="account-page notranslate" lang="en" translate="no">
        <AccountIntro
          titleClassName="delete-title"
          label="AGRHI Account Management"
          title={<>Delete your <em>AGRHI account.</em></>}
          description="You can request permanent deletion of your AGRHI account and the personal information associated with it. We may verify your identity before processing the request to protect your account from unauthorized deletion."
          highlightTitle="Your account security matters"
          highlightText="AGRHI may contact you using your registered contact details to verify that the deletion request was submitted by the account owner."
          jumpTo="#deletion-request"
          jumpLabel="Go to request form"
        />

        <div className="home-shell account-page-body deletion-layout">
          <section className="deletion-request" id="deletion-request" tabIndex={-1} aria-labelledby="deletion-request-title">
            <div className="account-page-heading">
              <Trash2 aria-hidden="true" />
              <div>
                <h2 id="deletion-request-title">Request account deletion</h2>
                <p>Submit the verified email address registered with your AGRHI account.</p>
              </div>
            </div>
            <ol className="deletion-steps">
              {deletionSteps.map(([title, description], index) => (
                <li key={title} aria-current={activeStage === index ? "step" : undefined}>
                  <span aria-hidden="true">{index + 1}</span>
                  <div><strong>{title}</strong><p>{description}</p></div>
                </li>
              ))}
            </ol>

            <form className="deletion-form" onSubmit={handleSubmit}>
              {(step === "start" || step === "verify") && (
                <div className="deletion-field">
                  <label htmlFor="deletion-email">Registered email address</label>
                  <input
                    ref={step === "start" ? activeField : null}
                    id="deletion-email"
                    type="email"
                    placeholder="example@email.com"
                    value={email}
                    onChange={(event) => setEmail(event.target.value)}
                    autoComplete="email"
                    aria-describedby="deletion-email-note"
                    readOnly={step === "verify" || loading}
                    required
                  />
                  <p id="deletion-email-note">Your email address will only be used to identify and verify the AGRHI account related to this deletion request.</p>
                </div>
              )}
              {step === "verify" && (
                <div className="deletion-field">
                  <label htmlFor="deletion-otp">Verification code</label>
                  <input ref={activeField} id="deletion-otp" value={otp} onChange={(event) => setOtp(event.target.value)}
                    autoComplete="one-time-code" inputMode="numeric" pattern="[0-9]{6}" maxLength={6} required />
                  <p>Codes expire after 10 minutes. Check your spam folder if the email hasn’t arrived.</p>
                </div>
              )}
              {step === "confirm" && (
                <label className="deletion-confirm">
                  <input ref={activeField} type="checkbox" checked={confirmed} onChange={(event) => setConfirmed(event.target.checked)} required />
                  <span>I confirm permanent deletion of my AGRHI account and associated data. I can cancel within seven days.</span>
                </label>
              )}
              {step === "status" && (
                <>
                  <div className="deletion-field">
                    <label htmlFor="deletion-receipt">Private request receipt</label>
                    <input ref={activeField} id="deletion-receipt" type="password" value={receipt} onChange={(event) => {
                      setReceipt(event.target.value);
                      setRequest(null);
                    }} autoComplete="off" readOnly={loading} aria-describedby="deletion-receipt-note" required />
                    <p id="deletion-receipt-note">Keep this receipt private. Copy it to check status or cancel from another browser.</p>
                  </div>
                  {request && (
                    <>
                      <p className="deletion-status" role="status">{requestLabels[request.state]} {request.needsAttention && request.state !== "completed" ? "Processing will be retried." : ""}</p>
                      {request.state === "queued" && cancellationDate && (
                        <p>{request.canCancel
                          ? <>You can cancel until <time dateTime={cancelUntil.toISOString()}>{cancellationDate}</time>.</>
                          : "The cancellation window has ended."}</p>
                      )}
                      <div className="deletion-actions">
                        <button type="button" className="home-button home-button--secondary" onClick={async () => {
                          try {
                            await navigator.clipboard.writeText(receipt.trim());
                            setStatus({ type: "success", message: "Private receipt copied." });
                          } catch {
                            setStatus({ type: "error", message: "Could not copy the receipt on this device." });
                          }
                        }}>Copy private receipt</button>
                        {request.canCancel && <button type="button" className="home-button home-button--secondary" disabled={loading} onClick={cancel}>Cancel deletion</button>}
                      </div>
                    </>
                  )}
                </>
              )}

              <div className="deletion-actions">
                <button type="submit" className="home-button home-button--primary" data-destructive={step === "confirm"} disabled={loading}>
                  {step === "confirm" && <Trash2 aria-hidden="true" />}
                  {loading ? "Please wait…" : {
                    start: "Send verification code", verify: "Verify account", confirm: "Confirm permanent deletion", status: "Check request status",
                  }[step]}
                </button>
                {step === "verify" && (
                  <button type="button" className="home-button home-button--secondary" disabled={loading || resendSeconds > 0} onClick={resendCode}>
                    {resendSeconds > 0 ? `Resend code in ${resendSeconds}s` : "Resend code"}
                  </button>
                )}
                <button type="button" className="home-button home-button--secondary" disabled={loading} onClick={() => {
                  setStatus({ type: "", message: "" });
                  setStep(step === "start" ? "status" : "start");
                  setOtp("");
                  setGrant("");
                  setConfirmed(false);
                }}>{step === "start" ? "Check an existing request" : step === "verify" ? "Change email" : "Start a new request"}</button>
              </div>
              {status.message && (
                <div role={status.type === "error" ? "alert" : "status"} className="deletion-status" data-error={status.type === "error"}>
                  {status.type === "success" && <Check aria-hidden="true" />}
                  <span>{status.message}</span>
                </div>
              )}
            </form>
          </section>

          <aside className="deletion-information">
            <section className="account-page-info">
              <div className="account-page-heading"><Database aria-hidden="true" /><h2>Data that will be deleted</h2></div>
              <ul className="account-page-list">
                {deletedData.map((item) => <li key={item}><Check aria-hidden="true" />{item}</li>)}
              </ul>
            </section>
            <section className="account-page-info">
              <div className="account-page-heading"><ShieldCheck aria-hidden="true" /><h2>Data that may be retained</h2></div>
              <p>Certain information may be retained when required for legal, regulatory, security, fraud-prevention, accounting, or compliance purposes. Any retained information will only be kept for the applicable retention period and will not be used for unrelated purposes.</p>
            </section>
          </aside>
        </div>
        <div className="home-shell">
          <AccountSupport title="Need help with account deletion?" description="Contact the AGRHI support team if you are unable to submit your request." />
        </div>
      </article>
    </>
  );
}
