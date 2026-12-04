import { useState } from "react";
import { LayoutGrid, List } from "lucide-react";
import "./recordView.css";

const choices = [
  { value: "list", label: "List", icon: List },
  { value: "grid", label: "Grid", icon: LayoutGrid },
];

export function useRecordView(collection, defaultView = "grid") {
  const key = `agrhi.admin.view.${collection}`;
  const [view, setView] = useState(() => {
    try {
      const saved = window.localStorage.getItem(key);
      if (saved === "list" || saved === "grid") return saved;
    } catch {
      // Keep the controls available in restricted browser sessions.
    }
    return defaultView;
  });

  function chooseView(nextView) {
    setView(nextView);
    try {
      window.localStorage.setItem(key, nextView);
    } catch {
      // The current view still works when storage is unavailable.
    }
  }

  return [view, chooseView];
}

export function RecordViewBar({ title, count, view, onChange, children }) {
  return (
    <div className="admin-record-toolbar">
      <div className="admin-record-toolbar-label">
        <h2>{title}</h2>
        {count != null && <span>{count.toLocaleString()} shown</span>}
      </div>
      <div className="admin-record-toolbar-controls">
        {children}
        <div className="admin-view-toggle" role="group" aria-label={`${title} layout`}>
          {choices.map(({ value, label, icon: Icon }) => (
            <button key={value} type="button" aria-pressed={view === value} onClick={() => onChange(value)}>
              <Icon aria-hidden="true" />{label}
            </button>
          ))}
        </div>
      </div>
    </div>
  );
}
