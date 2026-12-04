import { LogOut } from "lucide-react";
import { Link, NavLink, useNavigate } from "react-router-dom";
import { clearSession } from "../api/login";
import { ADMIN_GROUPS } from "../data/adminModules";
import { HOME_ASSETS } from "../data/publicPages";

export default function Sidebar({ onNavigate, drawer = false }) {
  const navigate = useNavigate();

  function signOut() {
    clearSession();
    onNavigate?.();
    navigate("/");
  }

  return (
    <div className="admin-sidebar">
      <Link className="admin-brand" to="/dashboard" onClick={onNavigate} aria-label="AGRHI admin dashboard">
        <img src={`${HOME_ASSETS}/mark.webp`} width="38" height="38" alt="" />
        <span><strong>AGRHI</strong><small>Admin workspace</small></span>
      </Link>
      <nav className="admin-menu" aria-label={drawer ? "Admin drawer navigation" : "Admin navigation"}>
        {ADMIN_GROUPS.map(({ title, modules }) => (
          <div className="admin-menu-group" key={title}>
            <p>{title}</p>
            <ul>
              {modules.map(({ path, title: label, icon: Icon }) => (
                <li key={path}>
                  <NavLink to={path} end onClick={onNavigate}><Icon aria-hidden="true" />{label}</NavLink>
                </li>
              ))}
            </ul>
          </div>
        ))}
      </nav>
      <button type="button" className="admin-sign-out" onClick={signOut}><LogOut aria-hidden="true" />Sign out</button>
    </div>
  );
}
