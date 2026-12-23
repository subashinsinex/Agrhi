import { useEffect, useRef } from "react";
import { SERVER_ADDR } from "../constant";

const storageKey = "agrhi_analytics_visitor";

function createVisitorId() {
  const { crypto } = window;
  if (crypto.randomUUID) return crypto.randomUUID();

  // Local HTTP origins can use random bytes even without randomUUID.
  const bytes = crypto.getRandomValues(new Uint8Array(16));
  bytes[6] = (bytes[6] & 0x0f) | 0x40;
  bytes[8] = (bytes[8] & 0x3f) | 0x80;
  const hex = Array.from(bytes, (byte) => byte.toString(16).padStart(2, "0")).join("");
  return [hex.slice(0, 8), hex.slice(8, 12), hex.slice(12, 16), hex.slice(16, 20), hex.slice(20)].join("-");
}

export default function useWebsiteAnalytics(pathname, trackPage) {
  const lastPage = useRef(null);

  useEffect(() => {
    if (!trackPage) lastPage.current = null;
    if (!trackPage || !SERVER_ADDR || navigator.globalPrivacyControl || navigator.doNotTrack === "1") return;

    function recordWhenVisible() {
      if (document.visibilityState !== "visible" || lastPage.current === pathname) return;
      lastPage.current = pathname;
      try {
        let visitorId = localStorage.getItem(storageKey);
        if (!visitorId) {
          visitorId = createVisitorId();
          localStorage.setItem(storageKey, visitorId);
        }
        void fetch(`${SERVER_ADDR}/api/analytics/visit`, {
          method: "POST",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify({ source: "web", visitorId }),
          credentials: "omit",
          redirect: "error",
          referrerPolicy: "no-referrer",
          keepalive: true,
        }).catch(() => {});
      } catch {
        // Analytics is optional when local storage or Web Crypto is unavailable.
      }
    }

    function recordRestoredPage(event) {
      if (!event.persisted) return;
      lastPage.current = null;
      recordWhenVisible();
    }

    recordWhenVisible();
    document.addEventListener("visibilitychange", recordWhenVisible);
    window.addEventListener("pageshow", recordRestoredPage);
    return () => {
      document.removeEventListener("visibilitychange", recordWhenVisible);
      window.removeEventListener("pageshow", recordRestoredPage);
    };
  }, [pathname, trackPage]);
}
