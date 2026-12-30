import { RecordViewBar, useRecordView } from "./admin/RecordView";
import React, { useEffect, useState, useCallback, useMemo } from "react";
import { axiosInstance } from "../api/login";
import { Search, Plus, Trash2, Edit, ExternalLink, MapPin } from "lucide-react";

// NOTE: This constant is assumed to be defined externally, keeping it here for context.
import { SERVER_ADDR } from "../constant";
import ModalDialog from "./ModalDialog";

const apiBase = `${SERVER_ADDR}/api/subsidies`;
const emptyForm = {
  id: "", title: "", description: "", state_name: "", link: "",
  application_opens_on: "", application_closes_on: "", availability_note: "",
};
const catalogueLabels = { published: "Published", upcoming: "Upcoming", expired: "Expired", archived: "Archived" };
const displayDate = new Intl.DateTimeFormat("en-IN", { dateStyle: "medium", timeZone: "UTC" });

const Subsidies = () => {
  const [view, setView] = useRecordView("subsidies");
  const [subsidies, setSubsidies] = useState([]);
  const [q, setQ] = useState("");
  const [catalogueView, setCatalogueView] = useState("current");
  const [showForm, setShowForm] = useState(false);
  const [selectedSubsidy, setSelectedSubsidy] = useState(null);
  const [form, setForm] = useState(emptyForm);
  const [formEdit, setFormEdit] = useState(false);
  const [msg, setMsg] = useState("");
  const [errorMsg, setErrorMsg] = useState("");
  const [isConfirmOpen, setIsConfirmOpen] = useState(false);
  const [subsidyToDelete, setSubsidyToDelete] = useState(null);
  const [stateNames, setStateNames] = useState([]);

  // NOTE: stateMap and state fetching simulation are removed
  // as the state name is now included in the main subsidy data fetch.

  const access_token = localStorage.getItem("access_token");

  // Fetch all subsidies from the backend
  // The backend now returns state name under the 'name' field for each subsidy.
  const fetchSubs = useCallback(async () => {
    setErrorMsg("");
    if (!access_token) {
      setErrorMsg("Authentication access_token missing. Cannot fetch data.");
      return;
    }
    try {
      const res = await axiosInstance.get(apiBase + "/admin/catalog", {
        headers: { Authorization: `Bearer ${access_token}` },
      });
      // The data structure here is assumed to be [{..., state_id: "X", name: "State Name"}, ...]
      setSubsidies(res.data || []);
    } catch (e) {
      setErrorMsg(
        "Could not load subsidies: " + (e.response?.data?.message || e.message)
      );
    }
  }, [access_token]);

  useEffect(() => {
    fetchSubs();
  }, [fetchSubs]);

  useEffect(() => {
    if (showForm) {
      axiosInstance
        .get("/api/subsidies/states")
        .then((response) => {
          setStateNames(response.data.map((row) => row.state_name)); // ['Tamil Nadu', ...]
        })
        .catch(() => setStateNames([]));
    }
  }, [showForm]);

  const handleSearch = (e) => setQ(e.target.value);

  const resetForm = (show = false) => {
    setForm(emptyForm);
    setFormEdit(false);
    setShowForm(show);
    setMsg("");
    setErrorMsg("");
  };

  const openAddForm = () => {
    setSelectedSubsidy(null); // Close detail view if open
    resetForm(true);
  };

  const openEditForm = (sub) => {
    // Note: 'sub' now includes 'name' property from the backend
    setForm({
      ...sub,
      application_opens_on: sub.application_opens_on || "",
      application_closes_on: sub.application_closes_on || "",
      availability_note: sub.availability_note || "",
    });
    setFormEdit(true);
    setShowForm(true);
    setSelectedSubsidy(null); // Close detail view when opening edit form
    setMsg("");
    setErrorMsg("");
  };

  const openDetailModal = (sub) => {
    setSelectedSubsidy(sub);
    setShowForm(false); // Ensure form is closed
    setMsg("");
    setErrorMsg("");
  };

  const closeDetailModal = () => setSelectedSubsidy(null);

  const handleChange = (e) =>
    setForm({ ...form, [e.target.name]: e.target.value });

  const handleSubmit = async (e) => {
    e.preventDefault();
    setMsg("");
    setErrorMsg("");

    try {
      const dataToSend = {
        title: form.title,
        description: form.description,
        state_name: form.state_name,
        link: form.link,
        application_opens_on: form.application_opens_on || null,
        application_closes_on: form.application_closes_on || null,
        availability_note: form.availability_note,
      };

      if (formEdit) {
        // Update existing subsidy
        await axiosInstance.put(
          apiBase + `/putSubsidy/${form.id}`,
          dataToSend,
          {
            headers: { Authorization: `Bearer ${access_token}` },
          }
        );
      } else {
        // Add new subsidy
        await axiosInstance.post(apiBase + "/postSubsidy", dataToSend, {
          headers: { Authorization: `Bearer ${access_token}` },
        });
      }
      resetForm(false);
      setMsg(formEdit ? "Subsidy updated." : "Subsidy added.");
      await fetchSubs();
    } catch (err) {
      setErrorMsg(
        "Failed to save subsidy: " +
          (err.response?.data?.message || err.message)
      );
    }
  };

  // --- Delete Modal Handlers ---

  const handleDeleteClick = (subsidy) => {
    setSubsidyToDelete(subsidy);
    setIsConfirmOpen(true);
    setSelectedSubsidy(null); // Close detail modal when confirming delete
    setMsg("");
    setErrorMsg("");
  };

  const cancelDelete = () => {
    setIsConfirmOpen(false);
    setSubsidyToDelete(null);
  };

  const confirmDelete = async () => {
    setIsConfirmOpen(false);
    if (!subsidyToDelete) return;

    try {
      await axiosInstance.delete(
        apiBase + `/deleteSubsidy/${subsidyToDelete.id}`,
        {
          headers: { Authorization: `Bearer ${access_token}` },
        }
      );
      await fetchSubs();
      setMsg(`Archived "${subsidyToDelete.title}".`);
    } catch (err) {
      setErrorMsg(
        "Archive failed: " + (err.response?.data?.message || err.message)
      );
    } finally {
      setSubsidyToDelete(null);
    }
  };

  const restoreSubsidy = async (subsidy) => {
    setErrorMsg("");
    try {
      await axiosInstance.post(apiBase + `/restoreSubsidy/${subsidy.id}`, null, {
        headers: { Authorization: `Bearer ${access_token}` },
      });
      setSelectedSubsidy(null);
      await fetchSubs();
      setMsg(`Restored "${subsidy.title}".`);
    } catch (err) {
      setErrorMsg("Restore failed: " + (err.response?.data?.message || err.message));
    }
  };

  // --- Filtering Logic ---

  const filteredSubs = useMemo(() => {
    const category = subsidies.filter(s => catalogueView === "current"
      ? s.catalog_status === "published" || s.catalog_status === "upcoming"
      : s.catalog_status === catalogueView);
    if (!q) return category;
    const lowerCaseQ = q.toLowerCase();

    return category.filter(
      (s) =>
        String(s.title ?? "")
          .toLowerCase()
          .includes(lowerCaseQ) ||
        String(s.description ?? "")
          .toLowerCase()
          .includes(lowerCaseQ) ||
        // Search by State ID
        String(s.state_id ?? "")
          .toLowerCase()
          .includes(lowerCaseQ) ||
        // Search by State Name (now 'name' property)
        String(s.state_name ?? "")
          .toLowerCase()
          .includes(lowerCaseQ)
    );
  }, [subsidies, q, catalogueView]);

  // --- Styles ---

  const directoryStyles = `

    
    .directory-bg {
      font-family: var(--ops-font);
      padding: 30px;
      background: transparent; /* Transparent to show Three.js background */
      min-height: 100dvh;
    }

    /* Header & Controls */
    .header-container {
      display: flex;
      justify-content: space-between;
      align-items: center;
      margin-bottom: 30px;
    }
    .main-title {
      font-size: 2.2rem;
      font-weight: 800;
      color: #1a202c;
    }

    .controls-group {
      display: flex;
      gap: 15px;
      align-items: center;
    }
    .search-box {
      position: relative;
    }
    .search-box input {
      width: 300px;
      padding: 10px 15px 10px 40px;
      border: 1px solid #e2e8f0;
      border-radius: 20px;
      font-size: 1rem;
      box-shadow: 0 1px 3px rgba(0, 0, 0, 0.05);
      transition: border-color 0.2s;
    }
    .search-box input:focus {
      border-color: var(--ops-primary);
      outline: none;
    }
    .search-box svg {
      position: absolute;
      left: 12px;
      top: 50%;
      transform: translateY(-50%);
      color: #6b7280;
      width: 20px;
      height: 20px;
    }
    
    .add-btn {
      background: var(--ops-primary);
      color: #fff;
      border: none;
      border-radius: 20px;
      padding: 10px 20px;
      cursor: pointer;
      font-size: 1rem;
      font-weight: 600;
      transition: background 0.2s, transform 0.1s;
      box-shadow: 0 4px 8px rgba(79, 70, 229, 0.3);
      display: flex;
      align-items: center;
    }
    .add-btn:hover {
      background: var(--ops-primary);
      transform: translateY(-1px);
    }
    .add-btn svg {
      margin-right: 5px;
      width: 20px;
      height: 20px;
    }

    /* Status Messages */
    .status-msg, .error-msg {
      padding: 12px;
      margin-bottom: 20px;
      border-radius: 8px;
      font-weight: 500;
    }
    .status-msg {
      color: #059669;
      background-color: #d1fae5;
      border: 1px solid #a7f3d0;
    }
    .error-msg {
      color: #ef4444;
      background-color: #fee2e2;
      border: 1px solid #fecaca;
    }

    /* Card Grid */
    .subsidy-card-grid {
      display: grid;
      grid-template-columns: repeat(auto-fill, minmax(320px, 1fr));
      gap: 30px;
    }

    /* Single Card */
    .subsidy-card {
      background: #fff;
      border-radius: 16px;
      padding: 25px;
      box-shadow: 0 10px 15px -3px rgba(0, 0, 0, 0.05), 0 4px 6px -2px rgba(0, 0, 0, 0.05);
      border-left: 5px solid var(--ops-primary); /* Primary color border */
      transition: transform 0.2s ease, box-shadow 0.2s ease;
      cursor: pointer; 
    }
    .subsidy-card:hover {
      transform: translateY(-3px);
      box-shadow: 0 15px 20px -5px rgba(0, 0, 0, 0.1), 0 6px 10px -3px rgba(0, 0, 0, 0.05);
    }

    .card-title {
      font-size: 1.1rem;
      font-weight: 700;
      color: #1a202c;
      margin-bottom: 10px;
    }
    
    /* Description truncation style */
    .card-description {
      font-size: 0.95rem;
      color: #4a5568;
      line-height: 1.5;
      margin-bottom: 15px;
      overflow: hidden;
      display: -webkit-box;
      -webkit-line-clamp: 2; /* Limit to 2 lines */
      -webkit-box-orient: vertical;
    }
    
    .card-info-row {
      display: flex;
      align-items: center;
      font-size: 0.9rem;
      color: #6b7280;
      margin-top: 5px;
      font-weight: 600;
    }
    .card-info-row svg {
      margin-right: 8px;
      width: 16px;
      height: 16px;
      color: #10b981; 
    }
    
    /* Form & Detail Modals */
    .modal-overlay, .delete-modal-overlay {
      position: fixed;
      inset: 0;
      background: rgba(0, 0, 0, 0.5);
      display: flex;
      align-items: center;
      justify-content: center;
      z-index: 1000;
      backdrop-filter: blur(4px);
    }
    .modal {
      background: #fff;
      padding: 30px;
      border-radius: 12px;
      box-shadow: 0 5px 25px rgba(0,0,0,0.4);
      max-width: 600px;
      width: 90%;
      max-height: 90dvh;
      overflow-y: auto;
      animation: fadeIn 0.3s;
      position: relative;
    }
    
    /* Detail Modal Specifics */
    .detail-modal .modal-title {
      display: flex;
      align-items: center;
      gap: 10px;
      margin-bottom: 10px;
    }
    .detail-modal-info p {
      margin-bottom: 15px;
      line-height: 1.6;
      color: #333;
    }
    .detail-modal-info strong {
      color: #1a202c;
      font-weight: 700;
      margin-right: 5px;
    }
    .detail-modal-info .info-block {
      background: #f0f4ff;
      border-radius: 8px;
      padding: 15px;
      margin-bottom: 20px;
    }
    
    /* Modal Buttons (reused) */
    .modal-title {
      font-size: 1.5rem;
      font-weight: 700;
      color: #1a202c;
      margin: 0 0 20px;
    }
    .form-group {
      margin-bottom: 15px;
    }
    .form-group label {
      display: block;
      font-size: 0.9rem;
      font-weight: 500;
      color: #4a5568;
      margin-bottom: 5px;
    }
    .modal input, .modal textarea {
      width: 100%;
      padding: 10px 12px;
      border: 1px solid #cbd5e1;
      border-radius: 8px;
      font-size: 1rem;
      box-sizing: border-box;
      resize: vertical;
    }
    .modal textarea[name="description"] {
      min-height: 125px;
    }
    .modal-actions {
      display: flex;
      justify-content: flex-end;
      gap: 10px;
      margin-top: 20px;
    }
    .modal-actions-start {
      justify-content: space-between;
    }
    .save-btn, .action-btn {
      background: var(--ops-primary);
      color: #fff;
      border: none;
      padding: 10px 20px;
      border-radius: 8px;
      font-weight: 600;
      cursor: pointer;
      transition: background 0.2s;
    }
    .cancel-btn {
      background: #e2e8f0;
      color: #1a202c;
      border: none;
      padding: 10px 20px;
      border-radius: 8px;
      font-weight: 600;
      cursor: pointer;
    }
    .save-btn:hover, .action-btn:hover { background: var(--ops-primary); }
    
    .delete-btn {
      background: #fee2e2;
      color: #ef4444;
      padding: 10px 20px;
      border-radius: 8px;
      font-weight: 600;
      cursor: pointer;
      border: none;
      transition: background 0.2s;
    }
    .delete-btn:hover {
      background: #fecaca;
    }
    
    .read-only-input {
      background-color: #f3f4f6;
      cursor: not-allowed;
    }

    /* Delete Modal Specifics */
    .delete-modal-content h2 {
      font-size: 1.5rem;
      color: #ef4444;
      margin-top: 0;
      margin-bottom: 15px;
      font-weight: 700;
    }
    .delete-modal-content p {
      margin-bottom: 25px;
      font-size: 1rem;
      color: #4a5568;
    }
    .confirm-delete-btn {
      background: #ef4444;
      color: #fff;
      border: none;
      padding: 10px 15px;
      border-radius: 8px;
      font-weight: 600;
      cursor: pointer;
      transition: background 0.2s;
    }
    .confirm-delete-btn:hover {
      background: #dc2626;
    }

    /* Media Queries for Responsiveness */
    @media (max-width: 768px) {
      .directory-bg { 
        padding: 15px; 
      }
      .header-container { flex-direction: column; align-items: flex-start; gap: 15px; }
      .controls-group { width: 100%; justify-content: space-between; gap: 10px; }
      .search-box input { width: 100%; max-width: none; }
      .main-title { font-size: 1.8rem; }
      .add-btn { flex: 1; justify-content: center; }
      .subsidy-card-grid { grid-template-columns: 1fr; }
      .modal { max-width: 95%; }
    }
  `;

  const renderDetailModal = ({ subsidy, onClose, onEdit, onDelete }) => (
    <ModalDialog className="modal-overlay" aria-labelledby="subsidy-detail-title" dismissOnBackdrop onClose={onClose}>
      <div className="modal detail-modal">
        <h2 id="subsidy-detail-title" className="modal-title">{subsidy.title}</h2>

        <div className="detail-modal-info">
          <div className="info-block">
            <p>
              <strong>Description:</strong> {subsidy.description}
            </p>
          </div>

          <p>
            <strong>Subsidy ID:</strong> {subsidy.id}
          </p>

          {/* Display State Name using the 'name' field from the subsidy object */}
          <p>
            <strong>State:</strong> {subsidy.state_name || "N/A"}
            <span
              style={{
                fontSize: "0.85em",
                color: "#6b7280",
                marginLeft: "8px",
              }}
            >
              (ID: {subsidy.state_id})
            </span>
          </p>

          {subsidy.link && (
            <p className="card-link">
              <strong>Official Link:</strong>
              <a
                href={subsidy.link}
                target="_blank"
                rel="noopener noreferrer"
                style={{ marginLeft: "5px" }}
              >
                {subsidy.link} <ExternalLink size={14} />
              </a>
            </p>
          )}
          <p><strong>Status</strong> {catalogueLabels[subsidy.catalog_status]}</p>
          {subsidy.application_opens_on && (
            <p><strong>Applications open</strong> {displayDate.format(new Date(subsidy.application_opens_on))}</p>
          )}
          {subsidy.application_closes_on && (
            <p><strong>Application deadline</strong> {displayDate.format(new Date(subsidy.application_closes_on))} (India time)</p>
          )}
          {subsidy.availability_note && <p>{subsidy.availability_note}</p>}
          {subsidy.archive_reason && <p><strong>Archive reason</strong> {subsidy.archive_reason}</p>}
        </div>

        <div className="modal-actions modal-actions-start">
          <div>
            {subsidy.catalog_status === "archived" ? (
              <button className="action-btn" onClick={() => restoreSubsidy(subsidy)}>Restore</button>
            ) : (
              <button className="delete-btn" onClick={() => onDelete(subsidy)}>
                <Trash2 size={16} /> Archive
              </button>
            )}
          </div>
          <div>
            <button
              className="action-btn"
              onClick={() => onEdit(subsidy)}
              style={{ marginRight: "10px" }}
            >
              <Edit size={16} /> Edit
            </button>
            <button className="cancel-btn" onClick={onClose}>
              Close
            </button>
          </div>
        </div>
      </div>
    </ModalDialog>
  );

  return (
    <div className="directory-bg">
      <style>{directoryStyles}</style>

      {/* Header with Search and Add Button */}
      <div className="header-container">
        <div className="controls-group">
          <div className="search-box">
            <Search />
            <input
              type="text"
              value={q}
              onChange={handleSearch}
              aria-label="Search subsidies"
              placeholder="Search by title, state, or description..."
            />
          </div>
          <button className="add-btn" onClick={openAddForm}>
            <Plus size={20} /> Add Subsidy
          </button>
        </div>
      </div>

      {/* Status Messages */}
      {msg && <div className="status-msg" role="status">{msg}</div>}
      {errorMsg && <div className="error-msg" role="alert">{errorMsg}</div>}

      <RecordViewBar title="Subsidy programmes" count={filteredSubs.length} view={view} onChange={setView}>
        <label className="admin-product-sort">
          Catalogue
          <select value={catalogueView} onChange={(event) => setCatalogueView(event.target.value)}>
            <option value="current">Published and upcoming</option>
            <option value="expired">Expired</option>
            <option value="archived">Archived</option>
          </select>
        </label>
      </RecordViewBar>
      {/* Subsidy Card Grid */}
      <div className="subsidy-card-grid admin-records" data-view={view}>
        {filteredSubs.length === 0 && (
          <div
            style={{
              textAlign: "center",
              color: "#6b7280",
              padding: "50px 0",
              gridColumn: "1 / -1",
            }}
          >
            No subsidies found matching "{q}" or the list is empty.
          </div>
        )}
        {filteredSubs.map((s) => (
          <div
            className="subsidy-card"
            key={s.id}
            onClick={() => openDetailModal(s)}
          >
            <h3 className="card-title">
              <button className="admin-record-title" type="button" onClick={(event) => {
                event.stopPropagation();
                openDetailModal(s);
              }}>{s.title}</button>
            </h3>

            {/* Truncated description */}
            <div className="card-description">{s.description}</div>
            {s.application_closes_on && (
              <small>{s.catalog_status === "expired" ? "Application period ended " : "Apply by "}{displayDate.format(new Date(s.application_closes_on))}</small>
            )}

            {/* START: Display State Name (now included in subsidy object) */}
            <div
              className="card-info-row"
              style={{
                marginTop: "10px",
                borderTop: "1px solid #f1f5f9",
                paddingTop: "10px",
              }}
            >
              <MapPin style={{ color: "#ef4444" }} />
              <span style={{ fontWeight: 700, color: "#1a202c" }}>State:</span>
              <span style={{ marginLeft: "5px", color: "var(--ops-primary)" }}>
                {s.state_name || "N/A"}
              </span>
            </div>
            {/* END: State Name Display */}
          </div>
        ))}
      </div>

      {/* Detail Modal */}
      {selectedSubsidy && renderDetailModal({
        subsidy: selectedSubsidy,
        onClose: closeDetailModal,
        onEdit: openEditForm,
        onDelete: handleDeleteClick,
      })}

      {/* Add/Edit Subsidy Modal */}
      {showForm && (
        <ModalDialog className="modal-overlay" aria-labelledby="subsidy-form-title" onClose={() => resetForm(false)}>
          <div className="modal">
            <h2 id="subsidy-form-title" className="modal-title">
              {formEdit ? "Edit Subsidy" : "Add New Subsidy"}
            </h2>
            <form onSubmit={handleSubmit} autoComplete="off">
              {/* ID Input Field - Required, Read-Only if editing */}
              {formEdit && (
                <div className="form-group">
                  <label>ID</label>
                  <input
                    name="id"
                    value={form.id}
                    readOnly
                    className="read-only-input"
                  />
                  <small
                    style={{ color: "#6b7280", display: "block", marginTop: 5 }}
                  >
                    ID is read-only.
                  </small>
                </div>
              )}

              <div className="form-group">
                <label>Title</label>
                <input
                  name="title"
                  value={form.title}
                  onChange={handleChange}
                  required
                />
              </div>
              <div className="form-group">
                <label>Description</label>
                <textarea
                  name="description"
                  value={form.description}
                  onChange={handleChange}
                  required
                />
              </div>
              <div className="form-group">
                <label>State</label>
                <select
                  name="state_name"
                  value={form.state_name}
                  onChange={handleChange}
                  required
                >
                  <option value="">Select State</option>
                  {stateNames.map((name) => (
                    <option key={name} value={name}>
                      {name}
                    </option>
                  ))}
                </select>
                {formEdit && (
                  <small
                    style={{ color: "#6b7280", display: "block", marginTop: 5 }}
                  >
                    Current State: {form.state_name}
                  </small>
                )}
              </div>

              <div className="form-group">
                <label htmlFor="subsidy-link">Official link</label>
                <input
                  id="subsidy-link"
                  name="link"
                  type="url"
                  value={form.link}
                  onChange={handleChange}
                  required
                />
              </div>
              <div className="form-group">
                <label htmlFor="subsidy-opens">Application opening date (optional)</label>
                <input id="subsidy-opens" type="date" name="application_opens_on"
                  value={form.application_opens_on} onChange={handleChange} />
              </div>
              <div className="form-group">
                <label htmlFor="subsidy-closes">Application deadline in India time (optional)</label>
                <input id="subsidy-closes" type="date" name="application_closes_on"
                  min={form.application_opens_on || undefined}
                  value={form.application_closes_on} onChange={handleChange} />
              </div>
              <div className="form-group">
                <label htmlFor="subsidy-availability">Programme period or local application details (optional)</label>
                <textarea id="subsidy-availability" name="availability_note"
                  value={form.availability_note} onChange={handleChange} />
              </div>
              <div className="modal-actions">
                <button
                  className="cancel-btn"
                  type="button"
                  onClick={() => resetForm(false)}
                >
                  Cancel
                </button>
                <button className="save-btn" type="submit">
                  {formEdit ? "Update Subsidy" : "Save Subsidy"}
                </button>
              </div>
            </form>
          </div>
        </ModalDialog>
      )}

      {/* Delete Confirmation Modal */}
      {isConfirmOpen && subsidyToDelete && (
        <ModalDialog className="delete-modal-overlay" aria-labelledby="subsidy-archive-title" onClose={cancelDelete}>
          <div className="modal delete-modal-content">
            <h2 id="subsidy-archive-title">Archive subsidy?</h2>
            <p>
              Archiving hides <strong>{subsidyToDelete.title}</strong> from farmers. You can restore it from the archived catalogue.
            </p>
            <div className="modal-actions">
              <button className="cancel-btn" onClick={cancelDelete}>
                Cancel
              </button>
              <button className="confirm-delete-btn" onClick={confirmDelete}>
                Archive
              </button>
            </div>
          </div>
        </ModalDialog>
      )}
    </div>
  );
};

export default Subsidies;
