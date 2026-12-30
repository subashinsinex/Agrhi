import { useEffect, useRef, useState } from "react";
import { Lock, Eye, EyeOff, Check, AlertTriangle, Loader } from "lucide-react";
import { axiosInstance } from "../api/login";
import { SERVER_ADDR } from "../constant";

const API_BASE_URL = `${SERVER_ADDR}/api/forgot-password`;
const VERIFY_TOKEN_URL = `${API_BASE_URL}/verify-token`;
const RESET_PASSWORD_URL = `${API_BASE_URL}/reset`;

const CSS_STYLES = `
      .reset-page {
        --primary: #23593f;
        --primary-hover: #174532;
        --text-main: #19291f;
        --text-muted: #526358;
        --border-color: #aebbaf;
      }

      .reset-page, .reset-page * { box-sizing: border-box; }

      .reset-page {
        min-height: 100dvh;
        width: 100%;
        display: flex;
        justify-content: center;
        align-items: center;
        background: transparent;
        padding: 20px;
        font-family: "Segoe UI", system-ui, sans-serif;
      }

      .reset-card {
        background: #ffffff;
        border-radius: 12px;
        box-shadow: 0 20px 25px -5px rgba(0, 0, 0, 0.1), 0 10px 10px -5px rgba(0, 0, 0, 0.04);
        padding: 40px 36px;
        width: 100%;
        max-width: 440px;
        position: relative;
      }

      .reset-header {
        text-align: center;
        margin-bottom: 32px;
      }

      .icon-container {
        display: inline-flex;
        align-items: center;
        justify-content: center;
        margin-bottom: 16px;
        color: var(--text-main);
      }

      .reset-title {
        font-size: 1.5rem;
        font-weight: 700;
        color: var(--text-main);
        margin: 0;
      }

      /* --- FIXED SNACKBAR STYLES --- */
      .status-snackbar {
        position: fixed;
        top: 24px;
        left: 0;
        width: 100%;
        display: flex;
        justify-content: center;
        pointer-events: none;
        z-index: 9999;
      }

      .status-message {
        pointer-events: auto;
        display: inline-flex;
        align-items: center;
        padding: 10px 20px;
        border-radius: 50px;
        font-size: 0.9rem;
        font-weight: 600;
        box-shadow: 0 10px 15px -3px rgba(0, 0, 0, 0.1), 0 4px 6px -2px rgba(0, 0, 0, 0.05);
        max-width: 90%;
        width: auto;
        animation: slideDown 0.4s cubic-bezier(0.16, 1, 0.3, 1);
      }

      @keyframes slideDown {
        from { transform: translateY(-100%); opacity: 0; }
        to { transform: translateY(0); opacity: 1; }
      }

      .status-message.info { background-color: #174532; color: white; }
      .status-message.success { background-color: #23593f; color: white; }
      .status-message.error { background-color: #b42318; color: white; }

      .msg-icon { margin-right: 8px; flex-shrink: 0; }

      .form-group { margin-bottom: 20px; }

      .reset-card label {
        display: block;
        font-size: 0.85rem;
        font-weight: 600;
        color: #475569;
        margin-bottom: 6px;
      }

      .input-wrapper {
        position: relative;
        display: flex;
        align-items: center;
      }

      .password-input {
        width: 100%;
        padding: 12px 52px 12px 14px;
        border: 1px solid var(--border-color);
        border-radius: 8px;
        font-size: 1rem;
        color: var(--text-main);
        transition: all 0.2s;
        outline: none;
        background: #f8fafc;
      }

      .password-input:focus {
        background: #fff;
        border-color: var(--primary);
        box-shadow: 0 0 0 3px rgba(35, 89, 63, 0.18);
      }

      .password-input:disabled {
        background-color: #f1f5f9;
        cursor: not-allowed;
        color: #94a3b8;
      }

      .toggle-button {
        position: absolute;
        right: 2px;
        width: 44px;
        height: 44px;
        justify-content: center;
        background: none;
        border: none;
        cursor: pointer;
        color: var(--text-muted);
        display: flex;
        align-items: center;
        transition: color 0.2s;
      }

      .toggle-button:hover:not(:disabled) { color: var(--text-main); }

      .submit-btn {
        width: 100%;
        padding: 14px;
        background-color: #526358;
        color: white;
        border: none;
        border-radius: 8px;
        font-size: 1rem;
        font-weight: 600;
        cursor: not-allowed;
        margin-top: 10px;
        display: flex;
        justify-content: center;
        align-items: center;
        gap: 8px;
        transition: all 0.2s;
      }

      .submit-btn:not(:disabled) {
        background-color: var(--primary);
        cursor: pointer;
      }

      .submit-btn:not(:disabled):hover {
        background-color: var(--primary-hover);
      }

      .spin { animation: spin 1s linear infinite; }
      @keyframes spin { 100% { transform: rotate(360deg); } }

      .reset-card p { margin: 8px 0 0; color: var(--text-muted); line-height: 1.5; }
      .reset-card .field-error { margin-top: 6px; color: #b42318; font-size: 0.85rem; font-weight: 600; }
      .password-input[aria-invalid="true"] { border-color: #b42318; }
      .reset-page button:focus-visible { outline: 2px solid var(--primary); outline-offset: 2px; }
      @media (prefers-reduced-motion: reduce) { .status-message, .spin { animation: none; } }
`;

const ResetPasswordPage = () => {
  // --- State Variables ---
  const [newPassword, setNewPassword] = useState("");
  const [confirmPassword, setConfirmPassword] = useState("");
  const [showNewPassword, setShowNewPassword] = useState(false);
  const [showConfirmPassword, setShowConfirmPassword] = useState(false);

  const [status, setStatus] = useState({
    type: "info",
    message: "Checking your link…",
  });
  const [isLoading, setIsLoading] = useState(false);
  const [isTokenValid, setIsTokenValid] = useState(false);
  const [isDone, setIsDone] = useState(false);
  const [canRetry, setCanRetry] = useState(false);
  const [verifyAttempt, setVerifyAttempt] = useState(0);
  const [showErrors, setShowErrors] = useState(false);
  const newPasswordRef = useRef(null);
  const confirmPasswordRef = useRef(null);
  const [token] = useState(() => {
    const fragment = new URLSearchParams(window.location.hash.slice(1));
    const query = new URLSearchParams(window.location.search);
    return fragment.get("token") || query.get("token");
  });

  // --- Derived State ---
  const passwordsMatch = newPassword === confirmPassword;
  const isPasswordValid = newPassword.length >= 8;

  useEffect(() => {
    if (!token) {
      setStatus({
        type: "error",
        message: "This page needs the link from your reset email. Open that link again, or request a new one from the app.",
      });
      setIsTokenValid(false);
      return;
    }

    const url = new URL(window.location.href);
    url.searchParams.delete("token");
    url.hash = "";
    window.history.replaceState(window.history.state, "", url);

    const verifyToken = async () => {
      setIsLoading(true);
      setCanRetry(false);
      setStatus({ type: "info", message: "Checking your link…" });

      try {
        const response = await axiosInstance.post(VERIFY_TOKEN_URL, {
          token,
        });

        if (response.data.success) {
          setIsTokenValid(true);
          setStatus({
            type: "success",
            message: "Link verified. Choose a new password.",
          });
        } else {
          setIsTokenValid(false);
          setStatus({
            type: "error",
            message: response.data.message || "Invalid or expired token.",
          });
        }
      } catch (error) {
        setIsTokenValid(false);
        setCanRetry(error.response?.status !== 400);
        setStatus({
          type: "error",
          message: error.response?.status === 400
            ? "This link is invalid or has expired. Request a new password reset from the app."
            : "We could not reach the server. Check your connection and try again.",
        });
      } finally {
        setIsLoading(false);
      }
    };

    verifyToken();
  }, [token, verifyAttempt]);

  // --- Auto-hide Snackbar ---
  useEffect(() => {
    if (!status.message) return;
    if (status.type === "error") return;

    const timer = setTimeout(() => {
      setStatus((prev) => ({ ...prev, message: "" }));
    }, 4000);

    return () => clearTimeout(timer);
  }, [status.message, status.type]);

  // --- 3. Submit Handler ---
  const handleSubmit = async (e) => {
    e.preventDefault();

    if (!isTokenValid) {
      setStatus({
        type: "error",
        message: "Cannot submit: Invalid or expired token.",
      });
      return;
    }

    if (!passwordsMatch || !isPasswordValid) {
      setShowErrors(true);
      (isPasswordValid ? confirmPasswordRef : newPasswordRef).current?.focus();
      return;
    }

    setIsLoading(true);
    setStatus({ type: "info", message: "Updating password…" });

    try {
      const response = await axiosInstance.post(RESET_PASSWORD_URL, {
        token: token,
        newPassword: newPassword,
      });

      if (response.data.success) {
        setStatus({ type: "success", message: "" });
        setIsDone(true);
        setNewPassword("");
        setConfirmPassword("");
        // prevent further edits
        setIsTokenValid(false);

        // Auto close / redirect after 10 seconds
        setTimeout(() => {
          // Try to close the window (works if opened by script)
          window.close();
          // If close is blocked, you can instead redirect:
          // window.location.href = "your-login-page-or-app-scheme";
        }, 10000);
      } else {
        setStatus({
          type: "error",
          message: response.data.message || "Reset failed.",
        });
      }
    } catch (error) {
      setStatus({
        type: "error",
        message: error.response?.status === 400
          ? error.response.data?.message || "Invalid or expired link."
          : "Could not reset the password. Please try again.",
      });
    } finally {
      setIsLoading(false);
    }
  };

  const toggleVisibility = (field) => {
    if (field === "new") setShowNewPassword(!showNewPassword);
    if (field === "confirm") setShowConfirmPassword(!showConfirmPassword);
  };

  // --- Render ---
  return (
    <>
      <style>{CSS_STYLES}</style>
      <main className="reset-page">
        {/* SNACKBAR COMPONENT */}
        {status.message && (isTokenValid || status.type !== "error") && (
          <div className="status-snackbar" role={status.type === "error" ? "alert" : "status"}>
            <div className={`status-message ${status.type}`}>
              {status.type === "error" && (
                <AlertTriangle size={18} className="msg-icon" />
              )}
              {status.type === "success" && (
                <Check size={18} className="msg-icon" />
              )}
              {status.type === "info" && (
                <Loader size={18} className="msg-icon spin" />
              )}
              <span>{status.message}</span>
            </div>
          </div>
        )}

        {/* Show reset card only when token is valid */}
        {isTokenValid && (
          <div className="reset-card">
            <div className="reset-header">
              <div className="icon-container">
                <Lock size={28} />
              </div>
              <h1 className="reset-title">Set a new password</h1>
            </div>

            <form onSubmit={handleSubmit} noValidate>
              {/* New Password */}
              <div className="form-group">
                <label htmlFor="newPassword">New password</label>
                <div className="input-wrapper">
                  <input
                    id="newPassword"
                    ref={newPasswordRef}
                    autoComplete="new-password"
                    aria-invalid={showErrors && !isPasswordValid}
                    aria-describedby="newPassword-note"
                    type={showNewPassword ? "text" : "password"}
                    className="password-input"
                    value={newPassword}
                    onChange={(e) => setNewPassword(e.target.value)}
                    required
                    disabled={!isTokenValid || isLoading}
                  />
                  <button
                    type="button"
                    className="toggle-button"
                    aria-label={showNewPassword ? "Hide new password" : "Show new password"}
                    onClick={() => toggleVisibility("new")}
                    disabled={!isTokenValid}
                  >
                    {showNewPassword ? <EyeOff size={18} /> : <Eye size={18} />}
                  </button>
                </div>
                {showErrors && !isPasswordValid
                  ? <p id="newPassword-note" className="field-error">Use at least 8 characters.</p>
                  : <p id="newPassword-note">At least 8 characters.</p>}
              </div>

              {/* Confirm Password */}
              <div className="form-group">
                <label htmlFor="confirmPassword">Confirm password</label>
                <div className="input-wrapper">
                  <input
                    id="confirmPassword"
                    ref={confirmPasswordRef}
                    autoComplete="new-password"
                    aria-invalid={showErrors && !passwordsMatch}
                    aria-describedby="confirmPassword-note"
                    type={showConfirmPassword ? "text" : "password"}
                    className="password-input"
                    value={confirmPassword}
                    onChange={(e) => setConfirmPassword(e.target.value)}
                    required
                    disabled={!isTokenValid || isLoading}
                  />
                  <button
                    type="button"
                    className="toggle-button"
                    aria-label={showConfirmPassword ? "Hide confirmed password" : "Show confirmed password"}
                    onClick={() => toggleVisibility("confirm")}
                    disabled={!isTokenValid}
                  >
                    {showConfirmPassword ? (
                      <EyeOff size={18} />
                    ) : (
                      <Eye size={18} />
                    )}
                  </button>
                </div>
                {showErrors && !passwordsMatch
                  ? <p id="confirmPassword-note" className="field-error">The passwords do not match.</p>
                  : null}
              </div>

              {/* Submit Button */}
              <button
                type="submit"
                className="submit-btn"
                disabled={isLoading}
              >
                {isLoading ? (
                  <>
                    <Loader size={20} className="spin" />
                    <span>Saving…</span>
                  </>
                ) : (
                  "Save new password"
                )}
              </button>
            </form>
          </div>
        )}

        {isDone && (
          <div className="reset-card" role="status">
            <div className="reset-header">
              <div className="icon-container"><Check size={28} aria-hidden="true" /></div>
              <h1 className="reset-title">Password updated</h1>
              <p>Open the AGRHI app and sign in with your new password. You can close this page.</p>
            </div>
          </div>
        )}

        {!isTokenValid && !isDone && status.type === "error" && (
          <div className="reset-card" role="alert">
            <div className="reset-header">
              <div className="icon-container"><AlertTriangle size={28} aria-hidden="true" /></div>
              <h1 className="reset-title">{canRetry ? "We could not check your link" : "This link cannot be used"}</h1>
              <p>{status.message}</p>
            </div>
            {canRetry && (
              <button type="button" className="submit-btn" onClick={() => setVerifyAttempt((attempt) => attempt + 1)}>Try again</button>
            )}
          </div>
        )}
      </main>
    </>
  );
};

export default ResetPasswordPage;
