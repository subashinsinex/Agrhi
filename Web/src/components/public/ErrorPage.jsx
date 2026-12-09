import { useEffect, useRef } from "react";
import "./errorPage.css";

export default function ErrorPage({ unavailable = false }) {
  const heading = useRef(null);
  const title = unavailable ? "AGRHI is temporarily unavailable" : "This page couldn’t load";
  const publicUrl = process.env.PUBLIC_URL || "";

  useEffect(() => {
    heading.current?.focus();
  }, []);

  return (
    <main className="error-page" aria-labelledby="error-page-title">
      <section className="error-page__card">
        <img src={`${publicUrl}/logo.png`} alt="AGRHI" width="64" height="64" />
        <h1 id="error-page-title" ref={heading} tabIndex={-1}>{title}</h1>
        <p>
          {unavailable
            ? "Please try again in a few minutes."
            : "Reload this page to try again, or return to the AGRHI homepage."}
        </p>
        <div className="error-page__actions">
          <button type="button" onClick={() => window.location.reload()}>Reload page</button>
          {!unavailable && <a href={`${publicUrl}/`}>Back to home</a>}
        </div>
      </section>
    </main>
  );
}
