import { Suspense, useEffect, useRef, useState } from "react";
import { X } from "lucide-react";
import { matchPath, Outlet, useLocation } from "react-router-dom";
import { ADMIN_MODULES } from "../../data/adminModules";
import { DESKTOP_BREAKPOINT } from "../../constant";
import Sidebar from "../sidebar";
import { Header } from "../header";
import "./admin.css";
import "./adminModules.css";

export default function AdminWorkspace() {
  const { pathname } = useLocation();
  const module = ADMIN_MODULES.find(({ path }) => matchPath(path, pathname));
  const [menuOpen, setMenuOpen] = useState(false);
  const dialog = useRef(null);
  const menuButton = useRef(null);
  const content = useRef(null);
  const previousPath = useRef(pathname);

  useEffect(() => {
    function syncSession(event) {
      if (event.storageArea === localStorage && (event.key === "refresh_token" || event.key === null)) {
        window.location.reload();
      }
    }
    window.addEventListener("storage", syncSession);
    return () => window.removeEventListener("storage", syncSession);
  }, []);

  useEffect(() => {
    const desktop = window.matchMedia(`(min-width: ${DESKTOP_BREAKPOINT}px)`);
    const closeOnDesktop = (event) => { if (event.matches) dialog.current?.close(); };
    desktop.addEventListener("change", closeOnDesktop);
    return () => desktop.removeEventListener("change", closeOnDesktop);
  }, []);

  useEffect(() => {
    if (previousPath.current === pathname) return;
    previousPath.current = pathname;
    dialog.current?.close();
    window.scrollTo(0, 0);
    content.current?.focus({ preventScroll: true });
  }, [pathname]);

  return (
    <div className="admin-workspace">
      <a className="admin-skip" href="#admin-main">Skip to workspace content</a>
      <aside className="admin-desktop-sidebar"><Sidebar /></aside>
      <dialog
        id="admin-navigation-drawer"
        className="admin-drawer"
        ref={dialog}
        aria-label="Admin navigation"
        onClose={() => {
          setMenuOpen(false);
          if (document.activeElement === document.body) menuButton.current?.focus();
        }}
      >
        <button type="button" className="admin-drawer-close" aria-label="Close admin navigation" onClick={() => dialog.current.close()}><X aria-hidden="true" /></button>
        {menuOpen && <Sidebar drawer onNavigate={() => dialog.current.close()} />}
      </dialog>
      <div className="admin-workspace-body">
        <Header module={module} menuRef={menuButton} menuOpen={menuOpen} onMenu={() => {
          dialog.current.showModal();
          setMenuOpen(true);
        }} />
        <main className="admin-main" id="admin-main" tabIndex={-1} ref={content}>
          {module.description && module.path !== "/feedback" && (
            <section className="admin-page-heading">
              <div className="admin-page-symbol"><module.icon aria-hidden="true" /></div>
              <p>{module.group}</p>
              <h1>{module.title}</h1>
              <p>{module.description}</p>
            </section>
          )}
          <Suspense fallback={<div className="route-loading" role="status"><span />Loading {module.title}…</div>}>
            <Outlet />
          </Suspense>
        </main>
      </div>
    </div>
  );
}
