import { RecordViewBar, useRecordView } from "./admin/RecordView";
import React, {
  useEffect,
  useState,
  useCallback,
  useMemo,
  useRef,
} from "react";
import { useSearchParams } from "react-router-dom";
import { axiosInstance } from "../api/login";
import {
  X,
  Mail,
  Phone,
  MapPin,
  Calendar,
  Search,
  Plus,
  Trash2,
  Edit,
  Users,
  Sprout,
  ShieldCheck,
  CheckCircle,
  AlertCircle,
  ShoppingBag,
  User,
  Leaf,
  Wind,
  CloudSun,
} from "lucide-react";

import { SERVER_ADDR } from "../constant";
import ModalDialog from "./ModalDialog";

// --- CONFIGURATION & THEME HELPERS ---

const categoryOptions = [
  {
    id: "582d0c0c-8bf2-4753-8c6c-1a398930b0e7",
    label: "Farmer",
    color: "#4CAF50",
    bg: "#E8F5E9",
  },
  {
    id: "c944ecb8-524d-483f-9610-ed9e2e985e49",
    label: "Expert",
    color: "#2E7D32",
    bg: "#C8E6C9",
  },
  {
    id: "4bf987aa-5067-4f07-a827-9c685e1fd1c1",
    label: "Admin",
    color: "#1B5E20",
    bg: "#A5D6A7",
  },
  {
    id: "c7f2d8e1-9a54-4a6c-8e37-5d2b1f8c4e12",
    label: "Retailer",
    color: "#05410eff",
    bg: "#FFF3E0",
  },
  {
    id: "a3e9a9b4-4c2d-4b1f-9b3b-23f5c4a7d901",
    label: "Consumer",
    color: "#012c0bff",
    bg: "#FFF8E1",
  },
];

const getCategoryDetails = (id) => {
  return (
    categoryOptions.find((c) => c.id.toString() === id.toString()) || {
      label: "User",
      color: "#666",
      bg: "#f0f0f0",
    }
  );
};

const apiBase = `${SERVER_ADDR}/api/users`;

const UserManage = () => {
  const [view, setView] = useRecordView("users");
  const [searchParams, setSearchParams] = useSearchParams();
  const selectedId = searchParams.get("userId")?.trim().toLowerCase() || "";
  const selectedCard = useRef(null);
  // State Management
  const [users, setUsers] = useState([]);
  const [loading, setLoading] = useState(true);
  const [statusMsg, setStatusMsg] = useState("");
  const [errorMsg, setErrorMsg] = useState("");
  const [isConfirmOpen, setIsConfirmOpen] = useState(false);
  const [userToDelete, setUserToDelete] = useState(null);
  const [searchTerm, setSearchTerm] = useState("");
  const [isFormVisible, setIsFormVisible] = useState(false);
  const [isSaving, setIsSaving] = useState(false);
  const [formError, setFormError] = useState("");
  const formDialogRef = useRef(null);

  // Dashboard Analytics (Simulated/Calculated)
  const stats = useMemo(
    () => ({
      total: users.length,
      farmers: users.filter((u) => u.category_id === categoryOptions[0].id)
        .length,
      experts: users.filter((u) => u.category_id === categoryOptions[1].id)
        .length,
      admins: users.filter((u) => u.category_id === categoryOptions[2].id)
        .length,
      retailers: users.filter((u) => u.category_id === categoryOptions[3].id)
        .length,
      consumers: users.filter((u) => u.category_id === categoryOptions[4].id)
        .length,
    }),
    [users],
  );

  // Form State
  const [form, setForm] = useState({
    name: "",
    dob: "",
    address: "",
    pincode: "",
    phone_number: "",
    email: "",
    password: "",
    category_id: "",
  });
  const [isEdit, setIsEdit] = useState(false);
  const access_token = localStorage.getItem("access_token");

  useEffect(() => {
    const dialog = formDialogRef.current;
    if (!isFormVisible || !dialog) return;
    dialog.showModal();
    return () => dialog.close();
  }, [isFormVisible]);

  // --- API OPERATIONS ---

  const fetchUsers = useCallback(async () => {
    setLoading(true);
    setErrorMsg("");
    if (!access_token) {
      setErrorMsg("Unauthorized: Please log in again.");
      setLoading(false);
      return;
    }
    try {
      const res = await axiosInstance.get(`${apiBase}/getUser`, {
        headers: { Authorization: `Bearer ${access_token}` },
      });

      const processed = res.data.map((u) => {
        let formattedDob = "Not Set";
        if (u.dob) {
          const date = new Date(u.dob);
          formattedDob = date.toLocaleDateString("en-GB", {
            day: "2-digit",
            month: "short",
            year: "numeric",
          });
        }
        return {
          ...u,
          categoryInfo: getCategoryDetails(u.category_id),
          formatted_dob: formattedDob,
        };
      });
      setUsers(processed || []);
    } catch (err) {
      setErrorMsg(
        "Failed to synchronize records: " +
          (err.response?.data?.message || err.message),
      );
    } finally {
      setLoading(false);
    }
  }, [access_token]);

  useEffect(() => {
    fetchUsers();
  }, [fetchUsers]);

  const handleChange = (e) =>
    setForm({ ...form, [e.target.name]: e.target.value });

  const resetForm = (showForm = true) => {
    setForm({
      name: "",
      dob: "",
      address: "",
      pincode: "",
      phone_number: "",
      email: "",
      password: "",
      category_id: "",
    });
    setIsEdit(false);
    setErrorMsg("");
    setStatusMsg("");
    setFormError("");
    setIsFormVisible(showForm);
  };

  const handleAddNewUser = () => {
    if (isFormVisible && !isEdit) {
      setIsFormVisible(false);
    } else {
      resetForm(true);
    }
  };

  const handleSubmit = async (e) => {
    e.preventDefault();
    if (isSaving) return;
    setIsSaving(true);
    setStatusMsg("");
    setErrorMsg("");
    setFormError("");
    try {
      if (isEdit) {
        await axiosInstance.put(`${apiBase}/putUser/${form.user_id}`, form, {
          headers: { Authorization: `Bearer ${access_token}` },
        });
        setStatusMsg("Profile updated successfully.");
      } else {
        await axiosInstance.post(`${apiBase}/postUser`, form, {
          headers: { Authorization: `Bearer ${access_token}` },
        });
        setStatusMsg("New member enrolled successfully.");
      }
      fetchUsers();
      setIsFormVisible(false);
    } catch (err) {
      setFormError(
        err?.response?.data?.message ||
          "Operation failed. Please check inputs.",
      );
    } finally {
      setIsSaving(false);
    }
  };

  const handleEdit = (user) => {
    setForm({
      user_id: user.user_id,
      name: user.name,
      dob: user.dob ? user.dob.split("T")[0] : "",
      address: user.address || "",
      pincode: user.pincode || "",
      phone_number: user.phone_number || "",
      email: user.email,
      password: "",
      category_id: user.category_id,
    });
    setFormError("");
    setIsEdit(true);
    setIsFormVisible(true);
  };

  const filteredUsers = useMemo(() => {
    if (selectedId) {
      return users.filter((user) => user.user_id?.toLowerCase() === selectedId);
    }
    const query = searchTerm.trim().toLowerCase();
    return users.filter(
      (u) =>
        [u.name, u.email, u.user_id].some((value) => value?.toLowerCase().includes(query)),
    );
  }, [users, searchTerm, selectedId]);

  const selectedUser = selectedId ? filteredUsers[0] : null;
  useEffect(() => {
    if (!loading && selectedUser) {
      selectedCard.current?.scrollIntoView?.({ block: "nearest" });
    }
  }, [loading, selectedUser]);

  function clearSelectedUser() {
    setSearchParams((previous) => {
      const next = new URLSearchParams(previous);
      next.delete("userId");
      return next;
    }, { replace: true });
  }

  // --- STYLING (AGRICULTURE MINIMALISM) ---

  const styles = `
    .ag-selected-account {
      display: flex;
      flex-wrap: wrap;
      justify-content: space-between;
      align-items: center;
      gap: 8px 16px;
      padding: 10px 12px;
      margin: 0 0 10px;
      background: var(--ops-tint);
      border-radius: 10px;
    }
    .ag-selected-account span { overflow-wrap: anywhere; }
    .ag-card[aria-current="true"] { outline: 2px solid var(--ops-primary); }


    .ag-wrapper {
      --ag-forest: var(--ops-primary);
      --ag-sage: var(--ops-muted);
      --ag-leaf: var(--ops-forest);
      --ag-sand: var(--ops-tint);
      --ag-clay: #D9C5B2;
      --ag-white: var(--ops-surface);
      --ag-slate: #34495E;
      --ag-shadow: rgba(27, 60, 53, 0.08);
      --radius-organic: var(--ops-radius);
      --transition: all 0.3s cubic-bezier(0.4, 0, 0.2, 1);
    }

    .ag-wrapper {
      min-height: 100dvh;
      background: transparent; /* Show Three.js background */
      font-family: var(--ops-font);
      padding: 30px;
      transition: margin-left 0.4s ease;
      color: var(--ag-forest);
      
    }

    /* Minimalist Dashboard Header */
    .ag-header {
      display: flex;
      justify-content: space-between;
      align-items: center;
      margin-bottom: 40px;
      gap: 20px;
      flex-wrap: wrap;
    }

    .ag-title h1 {
      font-size: 2.2rem;
      font-weight: 700;
      margin: 0;
      color: var(--ag-forest);
      display: flex;
      align-items: center;
      gap: 12px;
    }

    .ag-title p { color: var(--ag-sage); margin: 4px 0 0 0; font-size: 1rem; }

    /* Control Panel */
    .ag-controls { display: flex; gap: 16px; align-items: center; }

    .ag-search-bar {
      background: var(--ag-white);
      border-radius: 50px;
      padding: 8px 20px;
      display: flex;
      align-items: center;
      gap: 12px;
      box-shadow: 0 4px 15px var(--ag-shadow);
      border: 1px solid transparent;
      transition: var(--transition);
      width: 300px;
    }

    .ag-search-bar:focus-within { border-color: var(--ag-leaf); width: 350px; }
    .ag-search-bar input { border: none; outline: none; width: 100%; font-family: inherit; font-size: 0.95rem; }
    .ag-search-bar svg { color: var(--ag-sage); }

    .btn-ag {
      background: var(--ag-forest);
      color: var(--ag-white);
      border: none;
      padding: 12px 24px;
      border-radius: 50px;
      font-weight: 600;
      cursor: pointer;
      display: flex;
      align-items: center;
      gap: 8px;
      transition: var(--transition);
      box-shadow: 0 6px 15px rgba(27, 60, 53, 0.2);
    }

    .btn-ag:hover { background: var(--ag-leaf); transform: translateY(-2px); }
    .btn-ag.cancel { background: #E74C3C; }

    /* Stats Section */
    .ag-stats-grid {
      display: grid;
      grid-template-columns: repeat(auto-fit, minmax(200px, 1fr));
      gap: 20px;
      margin-bottom: 40px;
    }

    .ag-stat-card {
      background: var(--ag-white);
      padding: 20px;
      border-radius: var(--radius-organic);
      border: 1px solid rgba(139, 168, 136, 0.2);
      display: flex;
      align-items: center;
      gap: 16px;
      box-shadow: 0 4px 10px var(--ag-shadow);
    }

    .ag-stat-icon {
      width: 50px;
      height: 50px;
      border-radius: 16px;
      display: flex;
      align-items: center;
      justify-content: center;
      background: var(--ag-sand);
      color: var(--ag-leaf);
    }

    .ag-stat-info h4 { margin: 0; font-size: 0.8rem; font-weight: 600; color: var(--ag-sage); }
    .ag-stat-info h2 { margin: 0; font-size: 1.6rem; font-weight: 700; }

    .ag-user-dialog {
      box-sizing: border-box;
      width: min(calc(100% - 24px), 510px);
      max-height: calc(100dvh - 24px);
      padding: 0;
      border: 1px solid var(--ops-line);
      border-radius: var(--ops-radius);
      background: var(--ops-surface);
      color: var(--ops-forest);
      box-shadow: 0 20px 56px #10201832;
      overflow: auto;
    }

    .ag-user-dialog::backdrop { background: #10201888; }
    .ag-user-dialog-heading {
      display: flex;
      justify-content: space-between;
      align-items: flex-start;
      gap: 12px;
      padding: 14px 16px;
      border-bottom: 1px solid var(--ops-line);
    }
    .ag-user-dialog-heading h2 { margin: 4px 0; font-size: 1.2rem; }
    .ag-user-dialog-close {
      display: grid;
      place-items: center;
      flex: none;
      width: 40px;
      height: 40px;
      border: 1px solid var(--ops-line);
      border-radius: 8px;
      background: var(--ops-tint);
      color: var(--ops-primary);
      cursor: pointer;
    }

    .ag-form-grid {
      display: grid;
      grid-template-columns: repeat(2, minmax(0, 1fr));
      gap: 10px 12px;
      border: 0;
      padding: 14px 16px;
      margin: 0;
      min-width: 0;
    }

    .ag-input-group { min-width: 0; display: flex; flex-direction: column; gap: 5px; }
    .ag-input-group label { font-size: 0.82rem; font-weight: 650; }
    .ag-input-group--wide { grid-column: 1 / -1; }
    .ag-input-group input, .ag-input-group select {
      box-sizing: border-box;
      width: 100%;
      min-width: 0;
      min-height: 40px;
      padding: 7px 9px;
      border-radius: 8px;
      border: 1px solid var(--ops-line);
      background: var(--ops-surface);
      color: var(--ops-forest);
      font: inherit;
    }

    .ag-user-dialog :is(input, select, button):focus-visible { outline: 2px solid var(--ops-primary); outline-offset: 2px; }
    .ag-user-dialog .ag-alert { margin: 0 16px 12px; padding: 10px; border-radius: 8px; }
    .ag-user-dialog-actions {
      display: flex;
      justify-content: flex-end;
      flex-wrap: wrap;
      gap: 8px;
      padding: 10px 16px;
      border-top: 1px solid var(--ops-line);
      background: var(--ops-tint);
    }
    .ag-user-dialog-actions button {
      min-height: 40px;
      padding: 6px 14px;
      border: 1px solid var(--ops-line);
      border-radius: 8px;
      background: var(--ops-surface);
      color: var(--ops-primary);
      font: inherit;
      font-weight: 650;
      cursor: pointer;
    }
    .ag-user-dialog-actions button[type="submit"] { border-color: var(--ops-primary); background: var(--ops-primary); color: white; }
    .ag-user-dialog button:disabled { opacity: 0.58; cursor: default; }
    @media (max-width: 460px) {
      .ag-form-grid { grid-template-columns: minmax(0, 1fr); }
    }

    /* User Grid */
    .ag-user-grid {
      display: grid;
      grid-template-columns: repeat(auto-fill, minmax(320px, 1fr));
      gap: 30px;
    }

    .ag-card {
      background: var(--ag-white);
      border-radius: var(--radius-organic);
      padding: 30px;
      position: relative;
      border: 1px solid rgba(139, 168, 136, 0.1);
      transition: var(--transition);
      overflow: hidden;
    }

    .ag-card:hover { transform: translateY(-10px); box-shadow: 0 15px 35px var(--ag-shadow); }

    .ag-card::before {
        content: "";
        position: absolute;
        top: -20px;
        right: -20px;
        width: 100px;
        height: 100px;
        background: var(--ag-sand);
        border-radius: 50%;
        opacity: 0.5;
        z-index: 0;
    }

    .ag-card-header { position: relative; z-index: 1; display: flex; gap: 15px; align-items: center; margin-bottom: 25px; }
    .ag-avatar {
      width: 60px;
      height: 60px;
      border-radius: 20px;
      background: var(--ag-forest);
      color: white;
      display: flex;
      align-items: center;
      justify-content: center;
      font-size: 1.5rem;
      font-weight: 700;
      box-shadow: 0 8px 15px rgba(27, 60, 53, 0.15);
    }

    .ag-badge {
      font-size: 0.75rem;
      padding: 4px 12px;
      border-radius: 50px;
      font-weight: 700;
      text-transform: uppercase;
      letter-spacing: 0.5px;
    }

    .ag-card-body { position: relative; z-index: 1; display: flex; flex-direction: column; gap: 14px; }
    .ag-data-item { display: flex; align-items: center; gap: 10px; color: var(--ag-slate); font-size: 0.95rem; }
    .ag-data-item svg { color: var(--ag-sage); flex-shrink: 0; }

    .ag-card-actions {
      margin-top: 25px;
      padding-top: 20px;
      border-top: 1px solid #f0f0f0;
      display: flex;
      gap: 12px;
    }

    .btn-action {
      flex: 1;
      padding: 10px;
      border-radius: 12px;
      border: none;
      font-weight: 600;
      cursor: pointer;
      display: flex;
      align-items: center;
      justify-content: center;
      gap: 6px;
      font-size: 0.85rem;
      transition: var(--transition);
    }

    .btn-edit { background: var(--ag-sand); color: var(--ag-forest); }
    .btn-edit:hover { background: var(--ag-clay); }
    .btn-delete { background: #FFF5F5; color: #b42318; }
    .btn-delete:hover { background: #FED7D7; }

    /* Modals */
    .ag-overlay {
      position: fixed;
      inset: 0;
      background: rgba(27, 60, 53, 0.4);
      backdrop-filter: blur(8px);
      display: flex;
      align-items: center;
      justify-content: center;
      z-index: 9999;
      padding: 20px;
    }

    .ag-modal {
      background: white;
      padding: 40px;
      border-radius: var(--radius-organic);
      width: 100%;
      max-width: 450px;
      text-align: center;
      box-shadow: 0 30px 60px rgba(0,0,0,0.2);
    }

    /* Status Alerts */
    .ag-alert {
      padding: 16px;
      border-radius: 16px;
      margin-bottom: 24px;
      display: flex;
      align-items: center;
      gap: 12px;
      font-weight: 500;
    }
    .ag-alert.success { background: #EBFEEB; color: #2D5A27; border: 1px solid #D5F5D5; }
    .ag-alert.error { background: #FFF5F5; color: #C53030; border: 1px solid #FEB2B2; }

    /* Responsive */
    @media (max-width: 768px) {
      .ag-header { flex-direction: column; align-items: stretch; margin-top: 60px; }
      .ag-search-bar { width: 100%; }
      .ag-stats-grid { grid-template-columns: 1fr 1fr; }
    }
  `;

  return (
    <div className="ag-wrapper">
      <style>{styles}</style>

      {/* Header & Controls */}
      <div className="ag-header">

        <div className="ag-controls">
          <div className="ag-search-bar">
            <Search size={18} />
            <input
              type="text"
              aria-label="Search users"
              placeholder="Filter by name, email, or account ID..."
              value={searchTerm}
              onChange={(e) => {
                setSearchTerm(e.target.value);
                if (selectedId) clearSelectedUser();
              }}
            />
          </div>
          <button
            className={`btn-ag ${isFormVisible && !isEdit ? "cancel" : ""}`}
            onClick={handleAddNewUser}
          >
            {isFormVisible && !isEdit ? <X size={20} /> : <Plus size={20} />}
            {isFormVisible && !isEdit ? "Cancel" : "Add User"}
          </button>
        </div>
      </div>

      {/* Analytics Snapshot */}
      <div className="ag-stats-grid">
        <div className="ag-stat-card">
          <div className="ag-stat-icon">
            <Users size={22} />
          </div>
          <div className="ag-stat-info">
            <h4>Total Users</h4>
            <h2>{stats.total}</h2>
          </div>
        </div>
        <div className="ag-stat-card">
          <div className="ag-stat-icon">
            <Leaf size={22} />
          </div>
          <div className="ag-stat-info">
            <h4>Farmers</h4>
            <h2>{stats.farmers}</h2>
          </div>
        </div>
        <div className="ag-stat-card">
          <div className="ag-stat-icon">
            <Sprout size={22} />
          </div>
          <div className="ag-stat-info">
            <h4>Experts</h4>
            <h2>{stats.experts}</h2>
          </div>
        </div>
        <div className="ag-stat-card">
          <div className="ag-stat-icon">
            <ShieldCheck size={22} />
          </div>
          <div className="ag-stat-info">
            <h4>Admins</h4>
            <h2>{stats.admins}</h2>
          </div>
        </div>
        <div className="ag-stat-card">
          <div className="ag-stat-icon">
            <ShoppingBag size={22} />
          </div>
          <div className="ag-stat-info">
            <h4>Retailers</h4>
            <h2>{stats.retailers}</h2>
          </div>
        </div>
        <div className="ag-stat-card">
          <div className="ag-stat-icon">
            <User size={22} />
          </div>
          <div className="ag-stat-info">
            <h4>Consumers</h4>
            <h2>{stats.consumers}</h2>
          </div>
        </div>
      </div>

      {/* Feedback Messages */}
      {statusMsg && (
        <div className="ag-alert success" role="status">
          <CheckCircle size={20} /> {statusMsg}
        </div>
      )}
      {errorMsg && (
        <div className="ag-alert error" role="alert">
          <AlertCircle size={20} /> {errorMsg}
        </div>
      )}

      {isFormVisible && (
        <dialog
          className="ag-user-dialog"
          ref={formDialogRef}
          aria-labelledby="ag-user-dialog-title"
          onCancel={(event) => {
            event.preventDefault();
            if (!isSaving) resetForm(false);
          }}
          onClick={(event) => {
            if (event.target === event.currentTarget && !isSaving) resetForm(false);
          }}
        >
          <header className="ag-user-dialog-heading">
            <h2 id="ag-user-dialog-title">{isEdit ? "Edit user" : "Add user"}</h2>
            <button type="button" className="ag-user-dialog-close" aria-label="Close user form"
              onClick={() => resetForm(false)} disabled={isSaving}>
              <X size={18} aria-hidden="true" />
            </button>
          </header>
          <form onSubmit={handleSubmit}>
            <fieldset className="ag-form-grid" aria-label="User details" disabled={isSaving}>
              <div className="ag-input-group">
                <label htmlFor="ag-user-name">Full name</label>
                <input id="ag-user-name" name="name" value={form.name} onChange={handleChange} autoComplete="name" required />
              </div>
              <div className="ag-input-group">
                <label htmlFor="ag-user-email">Email address</label>
                <input id="ag-user-email" name="email" type="email" value={form.email} onChange={handleChange} autoComplete="email" required />
              </div>
              <div className="ag-input-group">
                <label htmlFor="ag-user-phone">Phone number</label>
                <input id="ag-user-phone" name="phone_number" type="tel" value={form.phone_number} onChange={handleChange} autoComplete="tel" required />
              </div>
              <div className="ag-input-group">
                <label htmlFor="ag-user-dob">Birth date</label>
                <input id="ag-user-dob" name="dob" type="date" value={form.dob} onChange={handleChange} autoComplete="bday" required />
              </div>
              <div className="ag-input-group">
                <label htmlFor="ag-user-category">User category</label>
                <select id="ag-user-category" name="category_id" value={form.category_id} onChange={handleChange} required>
                  <option value="">Select category</option>
                  {categoryOptions.map((category) => (
                    <option key={category.id} value={category.id}>{category.label}</option>
                  ))}
                </select>
              </div>
              <div className="ag-input-group">
                <label htmlFor="ag-user-pincode">Pincode</label>
                <input id="ag-user-pincode" name="pincode" value={form.pincode} onChange={handleChange} autoComplete="postal-code" required />
              </div>
              <div className="ag-input-group ag-input-group--wide">
                <label htmlFor="ag-user-address">Address</label>
                <input id="ag-user-address" name="address" value={form.address} onChange={handleChange} autoComplete="street-address" required />
              </div>
              <div className="ag-input-group ag-input-group--wide">
                <label htmlFor="ag-user-password">{isEdit ? "New password (optional)" : "Password"}</label>
                <input id="ag-user-password" name="password" type="password" value={form.password} onChange={handleChange}
                  autoComplete="new-password" required={!isEdit} />
              </div>
            </fieldset>
            {formError && <p className="ag-alert error" role="alert">{formError}</p>}
            <footer className="ag-user-dialog-actions">
              <button type="button" onClick={() => resetForm(false)} disabled={isSaving}>Cancel</button>
              <button type="submit" disabled={isSaving}>
                {isSaving ? "Saving…" : isEdit ? "Save changes" : "Add user"}
              </button>
            </footer>
          </form>
        </dialog>
      )}


      {/* User Data Grid */}
      <RecordViewBar title="Member directory" count={loading ? undefined : filteredUsers.length} view={view} onChange={setView} />
      {selectedId && (
        <div className="ag-selected-account">
          <span role="status">
            {loading ? "Finding account…" : selectedUser ? <>Selected account <code>{selectedUser.user_id}</code></> : "The selected account is unavailable."}
          </span>
          <button type="button" className="btn-action" onClick={clearSelectedUser}>Show all users</button>
        </div>
      )}
      {loading ? (
        <div style={{ textAlign: "center", padding: "100px" }}>
          <Wind
            size={40}
            className="ag-spin"
            style={{ color: "var(--ag-sage)" }}
          />
          <p style={{ color: "var(--ag-sage)", marginTop: "10px" }}>
            Cultivating data...
          </p>
        </div>
      ) : (
        <div className="ag-user-grid admin-records" data-view={view}>
          {filteredUsers.length > 0 ? (
            filteredUsers.map((u) => (
              <div className="ag-card" key={u.user_id}
                ref={selectedUser === u ? selectedCard : undefined}
                aria-current={selectedUser === u ? "true" : undefined}>
                <div className="ag-card-header">
                  <div className="ag-avatar">{u.name.charAt(0)}</div>
                  <div>
                    <h3 style={{ margin: 0, fontSize: "1.2rem" }}>{u.name}</h3>
                    <span
                      className="ag-badge"
                      style={{
                        background: u.categoryInfo.bg,
                        color: u.categoryInfo.color,
                      }}
                    >
                      {u.categoryInfo.label}
                    </span>
                  </div>
                </div>

                <div className="ag-card-body">
                  <div className="ag-data-item">
                    <Mail size={16} /> {u.email}
                  </div>
                  <div className="ag-data-item">
                    <Phone size={16} /> {u.phone_number}
                  </div>
                  <div className="ag-data-item">
                    <MapPin size={16} /> {u.address}
                  </div>
                  <div className="ag-data-item">
                    <Calendar size={16} /> {u.formatted_dob}
                  </div>
                </div>

                <div className="ag-card-actions">
                  <button
                    className="btn-action btn-edit"
                    onClick={() => handleEdit(u)}
                  >
                    <Edit size={16} /> Edit
                  </button>
                  <button
                    className="btn-action btn-delete"
                    onClick={() => {
                      setUserToDelete(u);
                      setIsConfirmOpen(true);
                    }}
                  >
                    <Trash2 size={16} /> Delete
                  </button>
                </div>
              </div>
            ))
          ) : (
            <div
              style={{
                gridColumn: "1 / -1",
                textAlign: "center",
                padding: "60px",
                background: "white",
                borderRadius: "24px",
              }}
            >
              <CloudSun size={48} color="#ddd" />
              <p style={{ color: "#999", marginTop: "15px" }}>
                {selectedId ? "No matching account in the directory." : <>No records found for "{searchTerm}"</>}
              </p>
            </div>
          )}
        </div>
      )}

      {/* Minimal Confirmation Modal */}
      {isConfirmOpen && (
        <ModalDialog className="ag-overlay" aria-labelledby="user-delete-title" onClose={() => setIsConfirmOpen(false)}>
          <div className="ag-modal">
            <div
              style={{
                background: "#FFF5F5",
                color: "#b42318",
                width: "60px",
                height: "60px",
                borderRadius: "50%",
                display: "flex",
                alignItems: "center",
                justifyContent: "center",
                margin: "0 auto 20px",
              }}
            >
              <AlertCircle size={30} />
            </div>
            <h2 id="user-delete-title" style={{ margin: "0 0 10px 0" }}>Remove Member?</h2>
            <p style={{ color: "#666", marginBottom: "30px" }}>
              Are you sure you want to delete{" "}
              <strong>{userToDelete?.name}</strong>? This will permanently
              queue permanent deletion of their account and associated data.
            </p>
            <div style={{ display: "flex", gap: "12px" }}>
              <button
                className="btn-ag"
                style={{ flex: 1, background: "#b42318" }}
                onClick={async () => {
                  try {
                    const response = await axiosInstance.delete(
                      `${apiBase}/deleteUser/${userToDelete.user_id}`,
                      {
                        headers: { Authorization: `Bearer ${access_token}` },
                      },
                    );
                    if (response.status !== 202 || response.data?.success !== true) {
                      throw new Error("Deletion request was not accepted");
                    }
                    setErrorMsg("Account deletion was queued. Refresh the list after processing.");
                    setIsConfirmOpen(false);
                  } catch (e) {
                    setErrorMsg("Failed to delete.");
                  }
                }}
              >
                Queue permanent deletion
              </button>
              <button
                className="btn-ag"
                style={{
                  flex: 1,
                  background: "#eee",
                  color: "#333",
                  boxShadow: "none",
                }}
                data-autofocus=""
                onClick={() => setIsConfirmOpen(false)}
              >
                Keep Profile
              </button>
            </div>
          </div>
        </ModalDialog>
      )}
    </div>
  );
};

export default UserManage;
