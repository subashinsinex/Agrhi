import { ArrowUpRight, Menu } from "lucide-react";
import { Link } from "react-router-dom";

export function Header({ module, onMenu, menuRef, menuOpen }) {
  return (
    <header className="admin-toolbar">
      <div className="admin-toolbar-location">
        <button className="admin-menu-trigger" type="button" ref={menuRef} onClick={onMenu} aria-label="Open admin navigation" aria-controls="admin-navigation-drawer" aria-expanded={menuOpen}>
          <Menu aria-hidden="true" />
        </button>
        <div><span>{module.group}</span><strong>{module.title}</strong></div>
      </div>
      <Link to="/" className="admin-site-link">Public website<ArrowUpRight aria-hidden="true" /></Link>
    </header>
  );
}
