import { useEffect, useRef, useState } from "react";
import { Eye, EyeOff, Leaf } from "lucide-react";
import { Link, useNavigate } from "react-router-dom";
import { login, storeSession } from "../api/login";
import { HOME_ASSETS } from "../data/publicPages";
import "./admin/admin.css";

export default function LoginForm() {
  const [phoneNumber, setPhoneNumber] = useState("");
  const [password, setPassword] = useState("");
  const [message, setMessage] = useState("");
  const [showPassword, setShowPassword] = useState(false);
  const [pending, setPending] = useState(false);
  const navigate = useNavigate();
  const attempt = useRef(0);

  useEffect(() => () => { attempt.current++; }, []);

  async function handleSubmit(event) {
    event.preventDefault();
    if (pending) return;
    const currentAttempt = ++attempt.current;
    const previousSession = localStorage.getItem("refresh_token");
    setPending(true);
    setMessage("");
    const result = await login(phoneNumber, password, "web");

    if (currentAttempt !== attempt.current) return;
    setPending(false);
    if (previousSession !== localStorage.getItem("refresh_token")) return;
    if (result.success && storeSession(result)) {
      navigate("/dashboard", { replace: true });
    } else {
      setMessage(result.message || "Could not sign in.");
    }
  }

  return (
    <div className="admin-login">
      <div className="admin-login-brand" style={{ "--ops-hero-image": `url("${HOME_ASSETS}/farmer-field-1080.webp")` }}>
        <Link className="admin-brand" to="/" aria-label="AGRHI public website">
          <img src={`${HOME_ASSETS}/mark.webp`} width="38" height="38" alt="" />
          <span><strong>AGRHI</strong><small>Public website</small></span>
        </Link>
        <div>
          <p className="admin-dashboard-kicker"><Leaf aria-hidden="true" />AGRHI administration</p>
          <h2>Admin workspace</h2>
        </div>
      </div>
      <div className="admin-login-body">
        <form className="admin-login-form" onSubmit={handleSubmit}>
          <div><h1>Admin sign in</h1><p>Use your AGRHI administrator account.</p></div>
          <div className="admin-login-field">
            <label htmlFor="admin-login-phone">Phone number</label>
            <input id="admin-login-phone" type="tel" autoComplete="username" value={phoneNumber} onChange={(event) => setPhoneNumber(event.target.value)} required />
          </div>
          <div className="admin-login-field">
            <label htmlFor="admin-login-password">Password</label>
            <div className="admin-login-password">
              <input id="admin-login-password" type={showPassword ? "text" : "password"} autoComplete="current-password" value={password} onChange={(event) => setPassword(event.target.value)} required />
              <button type="button" onClick={() => setShowPassword(!showPassword)} aria-label={showPassword ? "Hide password" : "Show password"}>
                {showPassword ? <EyeOff aria-hidden="true" /> : <Eye aria-hidden="true" />}
              </button>
            </div>
          </div>
          <button className="admin-login-submit" type="submit" disabled={pending}>{pending ? "Signing in…" : "Sign in"}</button>
          {message && <p className="admin-login-error" role="alert">{message}</p>}
        </form>
      </div>
    </div>
  );
}
