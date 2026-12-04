import { useEffect, useState } from "react";
import { CalendarDays, Mail, MapPin, Phone, ShieldCheck, UserRound } from "lucide-react";
import { axiosInstance } from "../api/login";
import { SERVER_ADDR } from "../constant";

const apiBase = `${SERVER_ADDR}/api/profile`;

function getUserId(token) {
  try {
    const segment = token?.split(".")[1];
    if (!segment) return "";
    const payload = JSON.parse(atob(segment.replace(/-/g, "+").replace(/_/g, "/")));
    return payload.user_id || payload.userid || "";
  } catch {
    return "";
  }
}

function formatDate(value) {
  if (!value) return null;
  const date = new Date(value);
  return Number.isNaN(date.getTime()) ? value : date.toLocaleDateString(undefined, {
    year: "numeric",
    month: "long",
    day: "numeric",
  });
}

function ProfileDetail({ icon: Icon, label, value }) {
  return (
    <div className="admin-profile-detail">
      <Icon aria-hidden="true" />
      <div><dt>{label}</dt><dd>{value || "Not provided"}</dd></div>
    </div>
  );
}

export default function Account() {
  const [profile, setProfile] = useState(null);
  const [error, setError] = useState("");
  const [attempt, setAttempt] = useState(0);
  const accessToken = localStorage.getItem("access_token");
  const userId = getUserId(accessToken);

  useEffect(() => {
    if (!accessToken || !userId) {
      setError("The account could not be identified. Sign in again.");
      return;
    }

    const controller = new AbortController();
    setError("");
    setProfile(null);
    axiosInstance.get(`${apiBase}/getUserDetails/${userId}`, {
      headers: { Authorization: `Bearer ${accessToken}` },
      signal: controller.signal,
    }).then(({ data }) => {
      if (!controller.signal.aborted) setProfile(data);
    }).catch((requestError) => {
      if (!controller.signal.aborted) {
        setError(requestError.response?.data?.message || "Could not load your account details.");
      }
    });
    return () => controller.abort();
  }, [accessToken, userId, attempt]);

  if (error) {
    return (
      <section className="admin-profile-state">
        <p role="alert">{error}</p>
        {accessToken && userId && <button type="button" onClick={() => setAttempt((value) => value + 1)}>Try again</button>}
      </section>
    );
  }

  if (!profile) return <p className="admin-profile-state" role="status">Loading profile…</p>;

  return (
    <section className="admin-profile" aria-labelledby="admin-profile-name">
      <header className="admin-profile-header">
        <div className="admin-profile-avatar"><UserRound aria-hidden="true" /></div>
        <div>
          <h2 id="admin-profile-name">{profile.name || "AGRHI member"}</h2>
          <p>{profile.user_category || "General user"}</p>
          <small>Account ID {userId}</small>
        </div>
      </header>
      <div className="admin-profile-panels">
        <section>
          <h3>Contact details</h3>
          <dl>
            <ProfileDetail icon={Mail} label="Email address" value={profile.email} />
            <ProfileDetail icon={Phone} label="Mobile number" value={profile.phone_number} />
            {typeof profile.email_verified === "boolean" && (
              <ProfileDetail icon={ShieldCheck} label="Email verification" value={profile.email_verified ? "Verified" : "Unverified"} />
            )}
          </dl>
        </section>
        <section>
          <h3>Personal details</h3>
          <dl>
            <ProfileDetail icon={CalendarDays} label="Date of birth" value={formatDate(profile.dob)} />
            <ProfileDetail icon={MapPin} label="Farm or home address" value={profile.address} />
            <ProfileDetail icon={MapPin} label="Region pincode" value={profile.pincode} />
          </dl>
        </section>
      </div>
    </section>
  );
}
