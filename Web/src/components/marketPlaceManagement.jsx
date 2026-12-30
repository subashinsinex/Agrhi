// src/pages/marketPlaceManagement.jsx

import React, { useEffect, useState, useMemo, useRef } from "react";
import {
  FaShoppingBasket,
  FaSearch,
  FaSync,
  FaFilter,
  FaEye,
  FaChevronLeft,
  FaChevronRight,
  FaSort,
  FaSortUp,
  FaSortDown,
  FaLeaf,
  FaStore,
  FaUsers,
  FaMapMarkerAlt,
  FaTimes,
} from "react-icons/fa";
import { axiosInstance } from "../api/login";
import { API_ORIGIN, resolveServerUrl, SERVER_ADDR } from "../constant";
import { RecordViewBar, useRecordView } from "./admin/RecordView";

/**
 * ------------------------------------------------------------------
 * CONSTANTS & CONFIGURATION
 * ------------------------------------------------------------------
 */
const API_BASE = `${SERVER_ADDR}/api/marketplace/admin`;
const productColumns = [
  ["product_name", "Product"],
  ["product_type", "Type"],
  ["seller_name", "Seller"],
  ["price_per_unit", "Price"],
  ["quantity_available", "Availability"],
];
const numericProductColumns = new Set(["price_per_unit", "quantity_available"]);

const THEME = {
  primary: "var(--ops-primary)", // Deep Forest Green
  primaryLight: "#0a7d2a",
  primaryFaint: "rgba(5, 82, 25, 0.08)",
  secondary: "var(--ops-ink)", // Dark Navy
  accent: "#2ecc71", // Bright Green
  danger: "#e74c3c",
  warning: "#f1c40f",
  success: "#27ae60",
  textMain: "#2c3e50",
  textMuted: "var(--ops-muted)",
  bgLight: "var(--ops-tint)",
  bgWhite: "var(--ops-surface)",
  border: "var(--ops-line)",
  shadowSmall: "0 2px 8px rgba(0,0,0,0.06)",
  shadowMedium: "0 8px 24px rgba(0,0,0,0.08)",
  shadowLarge: "0 16px 48px rgba(0,0,0,0.12)",
  radiusMedium: "var(--ops-radius)",
  radiusPill: "999px",
  fontFamily: "var(--ops-font)",
  transition: "all 0.25s cubic-bezier(0.4, 0, 0.2, 1)",
};

/**
 * ------------------------------------------------------------------
 * STYLES
 * ------------------------------------------------------------------
 */
const styles = {
  pageWrapper: {
    background: "transparent",
    padding: 0,
    fontFamily: THEME.fontFamily,
    color: THEME.textMain,
    boxSizing: "border-box",
  },
  container: {
    maxWidth: "1600px",
    margin: "0 auto",
  },

  // Stats
  statsGrid: {
    display: "grid",
    gridTemplateColumns: "repeat(auto-fit, minmax(min(148px, 100%), 1fr))",
    gap: "12px",
    marginBottom: "22px",
  },
  statCard: {
    backgroundColor: THEME.bgWhite,
    borderRadius: THEME.radiusMedium,
    padding: "14px",
    display: "flex",
    alignItems: "center",
    gap: "12px",
    border: `1px solid ${THEME.border}`,
  },
  statIconBox: {
    width: "36px",
    height: "36px",
    borderRadius: "8px",
    backgroundColor: THEME.bgLight,
    color: THEME.primary,
    display: "flex",
    alignItems: "center",
    justifyContent: "center",
    fontSize: "1.1rem",
    flexShrink: 0,
  },
  statContent: {
    display: "flex",
    flexDirection: "column",
  },
  statLabel: {
    fontSize: "0.8rem",
    fontWeight: 600,
    color: THEME.textMuted,
  },
  statValue: {
    fontSize: "1.5rem",
    fontWeight: 700,
    lineHeight: 1.2,
    color: THEME.secondary,
  },

  // Toolbar
  toolbar: {
    backgroundColor: THEME.bgWhite,
    borderRadius: THEME.radiusMedium,
    padding: "20px",
    boxShadow: THEME.shadowSmall,
    border: `1px solid ${THEME.border}`,
    marginBottom: "24px",
    display: "flex",
    flexDirection: "column",
    gap: "20px",
  },
  toolbarTop: {
    display: "flex",
    justifyContent: "space-between",
    alignItems: "center",
    flexWrap: "wrap",
    gap: "16px",
  },
  searchContainer: {
    position: "relative",
    flex: "1 1 300px",
    maxWidth: "500px",
  },
  searchIcon: {
    position: "absolute",
    left: "16px",
    top: "50%",
    transform: "translateY(-50%)",
    color: THEME.textMuted,
  },
  searchInput: {
    width: "100%",
    padding: "12px 12px 12px 48px",
    fontSize: "0.95rem",
    border: `2px solid ${THEME.bgLight}`,
    backgroundColor: THEME.bgLight,
    borderRadius: THEME.radiusPill,
    outline: "none",
    color: THEME.textMain,
    boxSizing: "border-box",
  },

  filterPanel: {
    paddingTop: "20px",
    borderTop: `1px solid ${THEME.border}`,
    display: "flex",
    flexWrap: "wrap",
    gap: "24px",
    alignItems: "center",
    animation: "fadeIn 0.3s ease",
  },
  filterGroup: {
    display: "flex",
    flexDirection: "column",
    gap: "8px",
  },
  label: {
    fontSize: "0.85rem",
    fontWeight: 600,
    color: THEME.secondary,
  },
  selectInput: {
    padding: "10px 16px",
    borderRadius: "8px",
    border: `1px solid ${THEME.border}`,
    fontSize: "0.9rem",
    outline: "none",
    cursor: "pointer",
  },

  // Table
  tableCard: {
    backgroundColor: THEME.bgWhite,
    borderRadius: THEME.radiusMedium,
    boxShadow: THEME.shadowMedium,
    border: `1px solid ${THEME.border}`,
    overflow: "hidden",
  },
  tableWrapper: {
    overflowX: "auto",
    width: "100%",
  },
  table: {
    width: "100%",
    borderCollapse: "collapse",
    minWidth: "1000px",
  },
  thead: {
    backgroundColor: THEME.bgLight,
    borderBottom: `1px solid ${THEME.border}`,
  },
  th: {
    padding: "16px 24px",
    textAlign: "left",
    fontSize: "0.8rem",
    fontWeight: 700,
    textTransform: "uppercase",
    color: THEME.textMuted,
    cursor: "pointer",
    userSelect: "none",
  },
  tr: {
    borderBottom: `1px solid ${THEME.border}`,
    transition: "background-color 0.15s ease",
  },
  td: {
    padding: "16px 24px",
    verticalAlign: "middle",
    fontSize: "0.9rem",
    color: THEME.textMain,
  },

  // Components
  btn: {
    display: "inline-flex",
    alignItems: "center",
    justifyContent: "center",
    gap: "8px",
    padding: "10px 20px",
    borderRadius: THEME.radiusPill,
    border: "none",
    fontSize: "0.9rem",
    fontWeight: 600,
    cursor: "pointer",
    transition: THEME.transition,
    textDecoration: "none",
  },
  btnPrimary: {
    backgroundColor: THEME.primary,
    color: "#fff",
  },
  btnSecondary: {
    backgroundColor: THEME.bgLight,
    color: THEME.textMain,
    border: `1px solid ${THEME.border}`,
  },
  btnGhost: {
    backgroundColor: "transparent",
    color: THEME.primary,
  },

  // Badges
  badge: {
    padding: "4px 10px",
    borderRadius: "6px",
    fontSize: "0.75rem",
    fontWeight: 700,
    textTransform: "uppercase",
  },
  badgeFarm: {
    display: "inline-block",
    width: "fit-content",
    padding: "3px 9px",
    borderRadius: "6px",
    fontSize: "0.75rem",
    fontWeight: 700,
    backgroundColor: "#e8f5e9",
    color: "#2e7d32",
    border: "1px solid #c8e6c9",
  },
  badgeRetail: {
    display: "inline-block",
    width: "fit-content",
    padding: "3px 9px",
    borderRadius: "6px",
    fontSize: "0.75rem",
    fontWeight: 700,
    backgroundColor: "#e3f2fd",
    color: "#1565c0",
    border: "1px solid #bbdefb",
  },

  // Modal
  modalHeader: {
    padding: "24px 32px",
    borderBottom: `1px solid ${THEME.border}`,
    display: "flex",
    justifyContent: "space-between",
    alignItems: "center",
    backgroundColor: "#fafbfc",
  },
  modalTitle: {
    fontSize: "1.25rem",
    fontWeight: 800,
    color: THEME.secondary,
    margin: 0,
  },
  modalBody: {
    padding: "32px",
    display: "grid",
    gridTemplateColumns: "1fr 1fr",
    gap: "24px",
  },
  detailRow: {
    marginBottom: "16px",
  },
  detailLabel: {
    fontSize: "0.8rem",
    color: THEME.textMuted,
    fontWeight: 600,
    marginBottom: "4px",
  },
  detailValue: {
    fontSize: "1rem",
    color: THEME.secondary,
    fontWeight: 500,
  },
  imageBox: {
    width: "100%",
    height: "200px",
    backgroundColor: "#f0f0f0",
    borderRadius: "12px",
    overflow: "hidden",
    display: "flex",
    alignItems: "center",
    justifyContent: "center",
    gridColumn: "1 / -1",
    marginBottom: "10px",
  },
  productImg: {
    width: "100%",
    height: "100%",
    objectFit: "cover",
  },
  emptyState: {
    padding: "60px",
    textAlign: "center",
    color: THEME.textMuted,
  },
  spinner: {
    width: "40px",
    height: "40px",
    border: `4px solid ${THEME.bgLight}`,
    borderTop: `4px solid ${THEME.primary}`,
    borderRadius: "50%",
    animation: "spin 1s linear infinite",
    margin: "0 auto",
  },
  // Pagination
  paginationBar: {
    padding: "16px 24px",
    display: "flex",
    justifyContent: "space-between",
    alignItems: "center",
    borderTop: `1px solid ${THEME.border}`,
    backgroundColor: "#fafbfc",
  },
  pageControls: {
    display: "flex",
    gap: "8px",
    alignItems: "center",
  },
  pageBtn: {
    width: "32px",
    height: "32px",
    borderRadius: "6px",
    border: `1px solid ${THEME.border}`,
    backgroundColor: "#fff",
    display: "flex",
    alignItems: "center",
    justifyContent: "center",
    cursor: "pointer",
  },
};

/**
 * ------------------------------------------------------------------
 * UTILITY FUNCTIONS
 * ------------------------------------------------------------------
 */
const formatCurrency = (amount) => {
  if (amount === null || amount === undefined) return "-";
  return new Intl.NumberFormat("en-IN", {
    style: "currency",
    currency: "INR",
    minimumFractionDigits: 0,
  }).format(amount);
};

// Global Styles Injection
const GlobalStyles = () => (
  <style>
    {`
      @keyframes spin { 0% { transform: rotate(0deg); } 100% { transform: rotate(360deg); } }
      @keyframes fadeIn { from { opacity: 0; transform: translateY(10px); } to { opacity: 1; transform: translateY(0); } }
      @keyframes slideUp { from { opacity: 0; transform: translateY(30px); } to { opacity: 1; transform: translateY(0); } }
      
      ::-webkit-scrollbar { width: 8px; height: 8px; }
      ::-webkit-scrollbar-track { background: #f1f1f1; }
      ::-webkit-scrollbar-thumb { background: #c1c1c1; border-radius: 4px; }
    `}
  </style>
);

/**
 * ------------------------------------------------------------------
 * SUB-COMPONENTS
 * ------------------------------------------------------------------
 */
const Button = ({
  children,
  onClick,
  variant = "primary",
  icon: Icon,
  disabled,
}) => {
  let btnStyle = { ...styles.btn };
  if (variant === "primary") btnStyle = { ...btnStyle, ...styles.btnPrimary };
  if (variant === "secondary")
    btnStyle = { ...btnStyle, ...styles.btnSecondary };
  if (variant === "ghost") btnStyle = { ...btnStyle, ...styles.btnGhost };

  if (disabled) btnStyle = { ...btnStyle, opacity: 0.5, cursor: "not-allowed" };

  return (
    <button
      style={btnStyle}
      onClick={disabled ? undefined : onClick}
      disabled={disabled}
    >
      {Icon && <Icon size={14} />}
      {children}
    </button>
  );
};

function getImageUrl(imagePath) {
  const value = imagePath?.trim();
  if (!value || value.toLowerCase() === "no-image") return null;
  try {
    const url = resolveServerUrl(value);
    return url.protocol === "http:" || url.protocol === "https:" ? url : null;
  } catch {
    return null;
  }
}

function ProductImage({ imagePath, alt = "", loading, style }) {
  const url = getImageUrl(imagePath);
  const [publicImageFailed, setPublicImageFailed] = useState(false);
  const [privateImage, setPrivateImage] = useState(null);
  const filename = url?.origin === API_ORIGIN
    ? /^(?:\/v1)?\/uploads\/product_image\/([a-z0-9_-]{1,128}\.(?:jpe?g|png))$/i.exec(url.pathname)?.[1]
    : undefined;

  useEffect(() => {
    if (!publicImageFailed || !filename) return;

    const controller = new AbortController();
    let objectUrl;
    axiosInstance.get(`${API_BASE}/product-images/${filename}`, {
      headers: { Authorization: `Bearer ${localStorage.getItem("access_token")}` },
      responseType: "blob",
      signal: controller.signal,
    }).then(({ data }) => {
      if (controller.signal.aborted) return;
      objectUrl = URL.createObjectURL(data);
      setPrivateImage(objectUrl);
    }).catch(() => {
      // Keep the placeholder when the file is unavailable.
    });

    return () => {
      controller.abort();
      if (objectUrl) URL.revokeObjectURL(objectUrl);
    };
  }, [publicImageFailed, filename]);

  const src = publicImageFailed ? privateImage : url?.href;
  return src ? (
    <img src={src} alt={alt} loading={loading} style={style} onError={() => {
      if (publicImageFailed) setPrivateImage(null);
      else setPublicImageFailed(true);
    }} />
  ) : (
    <FaShoppingBasket size={style ? 48 : undefined} aria-hidden="true" />
  );
}

// Product Details Modal
const ProductDetailsModal = ({ isOpen, onClose, product, loading }) => {
  const dialog = useRef(null);
  useEffect(() => {
    if (isOpen && dialog.current && !dialog.current.open) dialog.current.showModal();
  }, [isOpen]);

  if (!isOpen) return null;
  return (
    <dialog
      ref={dialog}
      className="admin-product-dialog"
      aria-labelledby="marketplace-product-title"
      onClose={onClose}
      onClick={(event) => {
        if (event.target === event.currentTarget) dialog.current.close();
      }}
    >
      <div>
        <div style={styles.modalHeader}>
          <h2 id="marketplace-product-title" style={styles.modalTitle}>Product details</h2>
          <button className="admin-product-close" type="button" aria-label="Close product details" onClick={() => dialog.current.close()}>
            <FaTimes aria-hidden="true" />
          </button>
        </div>

        {loading ? (
          <div style={{ padding: "60px", textAlign: "center" }}>
            <div style={styles.spinner}></div>
            <p style={{ marginTop: "16px", color: THEME.textMuted }}>
              Loading details...
            </p>
          </div>
        ) : product ? (
          <div style={styles.modalBody}>
            <div style={styles.imageBox}>
              <ProductImage
                key={product.image_url}
                imagePath={product.image_url}
                alt={product.product_name}
                style={{ width: "100%", height: "150px", objectFit: "cover" }}
              />
            </div>

            <div style={{ ...styles.detailRow, gridColumn: "1 / -1" }}>
              <h2 style={{ margin: "0 0 8px 0", color: THEME.secondary }}>
                {product.product_name}
              </h2>
              <span
                style={
                  product.product_type === "farm"
                    ? styles.badgeFarm
                    : styles.badgeRetail
                }
              >
                {product.product_type === "farm"
                  ? "Farm Product"
                  : "Retail Product"}
              </span>
            </div>

            <div style={styles.detailRow}>
              <div style={styles.detailLabel}>Variety/Brand</div>
              <div style={styles.detailValue}>
                {product.variety || product.brand || "-"}
              </div>
            </div>

            <div style={styles.detailRow}>
              <div style={styles.detailLabel}>Price</div>
              <div style={styles.detailValue}>
                {formatCurrency(product.price_per_unit)} / {product.unit}
              </div>
            </div>

            <div style={styles.detailRow}>
              <div style={styles.detailLabel}>Available Quantity</div>
              <div style={styles.detailValue}>
                {product.quantity_available} {product.unit}
              </div>
            </div>

            <div style={styles.detailRow}>
              <div style={styles.detailLabel}>Seller</div>
              <div style={styles.detailValue}>{product.seller_name}</div>
            </div>

            <div style={styles.detailRow}>
              <div style={styles.detailLabel}>Phone</div>
              <div style={styles.detailValue}>
                {product.seller_phone || "N/A"}
              </div>
            </div>

            <div style={{ ...styles.detailRow, gridColumn: "1 / -1" }}>
              <div style={styles.detailLabel}>Description</div>
              <div
                style={{
                  ...styles.detailValue,
                  fontSize: "0.9rem",
                  lineHeight: 1.5,
                }}
              >
                {product.description || "No description provided."}
              </div>
            </div>

            <div style={{ ...styles.detailRow, gridColumn: "1 / -1" }}>
              <div style={styles.detailLabel}>Location</div>
              <div
                style={{
                  ...styles.detailValue,
                  fontSize: "0.9rem",
                  display: "flex",
                  alignItems: "center",
                  gap: "6px",
                }}
              >
                <FaMapMarkerAlt color={THEME.danger} />
                {product.seller_address ||
                  product.shop_address ||
                  "Address not available"}
              </div>
            </div>
          </div>
        ) : (
          <div
            style={{
              padding: "40px",
              textAlign: "center",
              color: THEME.danger,
            }}
          >
            Failed to load details.
          </div>
        )}
      </div>
    </dialog>
  );
};

/**
 * ------------------------------------------------------------------
 * MAIN COMPONENT: MarketPlaceManagement
 * ------------------------------------------------------------------
 */
const MarketPlaceManagement = () => {
  const [view, setView] = useRecordView("marketplace", "list");
  // --- STATE ---
  const [products, setProducts] = useState([]);
  const [loading, setLoading] = useState(true);
  const [loadError, setLoadError] = useState(false);
  const [refreshCount, setRefreshCount] = useState(0);

  // Filters
  const [searchTerm, setSearchTerm] = useState("");
  const [filterType, setFilterType] = useState("all"); // 'all', 'farm', 'retail'
  const [isFilterOpen, setIsFilterOpen] = useState(false);

  // Pagination (Frontend)
  const [currentPage, setCurrentPage] = useState(1);
  const [itemsPerPage] = useState(10);
  const [sortConfig, setSortConfig] = useState({
    key: "product_name",
    direction: "asc",
  });

  // Product Details Modal
  const [selectedProductId, setSelectedProductId] = useState(null);
  const [selectedProductData, setSelectedProductData] = useState(null);
  const [detailsLoading, setDetailsLoading] = useState(false);

  useEffect(() => {
    let ignore = false;
    setLoading(true);
    setLoadError(false);

    async function loadProducts() {
      try {
        const accessToken = localStorage.getItem("access_token");
        const response = await axiosInstance.get(`${API_BASE}/products`, {
          headers: { Authorization: `Bearer ${accessToken}` },
        });

        if (!ignore) {
          setProducts(response.data.products);
          setCurrentPage(1);
        }
      } catch (error) {
        if (!ignore) {
          console.error("Error fetching marketplace data:", error);
          setLoadError(true);
        }
      } finally {
        if (!ignore) setLoading(false);
      }
    }

    loadProducts();
    return () => {
      ignore = true;
    };
  }, [refreshCount]);

  // Fetch Single Product Details
  const fetchProductDetails = async (id, type) => {
    setDetailsLoading(true);
    const accessToken = localStorage.getItem("access_token");
    try {
      const response = await axiosInstance.get(`${API_BASE}/products/${id}`, {
        headers: { Authorization: `Bearer ${accessToken}` },
        params: { product_type: type },
      });
      setSelectedProductData(response.data.product);
    } catch (error) {
      console.error("Error fetching details:", error);
      setSelectedProductData(null);
    } finally {
      setDetailsLoading(false);
    }
  };

  const handleOpenDetails = (product) => {
    setSelectedProductId(product.product_id);
    fetchProductDetails(product.product_id, product.product_type);
  };

  const handleCloseDetails = () => {
    setSelectedProductId(null);
    setSelectedProductData(null);
  };

  // --- SORTING & PAGINATION (Frontend Side) ---

  const stats = useMemo(() => {
    const sellers = new Set();
    let farmProducts = 0;
    for (const product of products) {
      if (product.product_type === "farm") farmProducts++;
      sellers.add(`${product.product_type}:${product.seller_id}`);
    }
    return { farmProducts, sellers: sellers.size };
  }, [products]);

  const sortedProducts = useMemo(() => {
    const { key, direction } = sortConfig;
    const order = direction === "asc" ? 1 : -1;
    const search = searchTerm.trim().toLowerCase();
    const matchingProducts = products.filter((product) =>
      (filterType === "all" || product.product_type === filterType) &&
      (!search || product.product_name?.toLowerCase().includes(search) ||
        product.description?.toLowerCase().includes(search))
    );
    return matchingProducts.sort((a, b) => {
      const first = a[key];
      const second = b[key];
      if (numericProductColumns.has(key)) {
        const left = Number.parseFloat(first);
        const right = Number.parseFloat(second);
        if (!Number.isFinite(left)) return Number.isFinite(right) ? 1 : 0;
        if (!Number.isFinite(right)) return -1;
        return (left - right) * order;
      }
      return String(first ?? "").localeCompare(String(second ?? ""), undefined, { sensitivity: "base" }) * order;
    });
  }, [products, sortConfig, searchTerm, filterType]);

  const totalPages = Math.ceil(sortedProducts.length / itemsPerPage);
  const paginatedProducts = useMemo(() => {
    const start = (currentPage - 1) * itemsPerPage;
    return sortedProducts.slice(start, start + itemsPerPage);
  }, [sortedProducts, currentPage, itemsPerPage]);

  const handleSort = (key) => {
    let direction = "asc";
    if (sortConfig.key === key && sortConfig.direction === "asc") {
      direction = "desc";
    }
    setSortConfig({ key, direction });
  };

  const getSortIcon = (key) => {
    if (sortConfig.key !== key) return <FaSort size={12} color="#ccc" />;
    return sortConfig.direction === "asc" ? (
      <FaSortUp size={12} color={THEME.primary} />
    ) : (
      <FaSortDown size={12} color={THEME.primary} />
    );
  };

  function productType(product) {
    const fromFarm = product.product_type === "farm";
    return <span style={fromFarm ? styles.badgeFarm : styles.badgeRetail}>{fromFarm ? "Farm" : "Retail"}</span>;
  }

  function availability(product) {
    if (!product.is_available) {
      return <span className="admin-product-out-of-stock">Unavailable</span>;
    }
    return product.quantity_available > 0 ? (
      <span className="admin-product-in-stock">In stock ({product.quantity_available})</span>
    ) : <span className="admin-product-out-of-stock">Out of stock</span>;
  }

  function productImage(product) {
    return (
      <div className="admin-product-image">
        <ProductImage key={product.image_url} imagePath={product.image_url} loading="lazy" />
      </div>
    );
  }

  function productPrice(product) {
    return formatCurrency(product.price_per_unit) + " / " + product.unit;
  }

  const renderRow = (product) => (
    <tr key={product.product_type + "_" + product.product_id} style={styles.tr}>
      <td style={styles.td}>
        <div className="admin-product-table-name">
          {productImage(product)}
          <div><strong>{product.product_name}</strong><small>{product.variety || product.product_type_label}</small></div>
        </div>
      </td>
      <td style={styles.td}>{productType(product)}</td>
      <td style={styles.td}>{product.seller_name}</td>
      <td style={styles.td}>{productPrice(product)}</td>
      <td style={styles.td}>{availability(product)}</td>
      <td style={styles.td}>
        <Button variant="ghost" icon={FaEye} onClick={() => handleOpenDetails(product)}>View</Button>
      </td>
    </tr>
  );

  const renderCard = (product) => (
    <article className="admin-product-card" key={product.product_type + "_" + product.product_id}>
      {productImage(product)}
      <div className="admin-product-body">
        <div className="admin-product-meta">{productType(product)}{availability(product)}</div>
        <h3>{product.product_name}</h3>
        {product.variety && <p>{product.variety}</p>}
        <dl>
          <div><dt>Seller</dt><dd>{product.seller_name || "?"}</dd></div>
          <div><dt>Price</dt><dd>{productPrice(product)}</dd></div>
        </dl>
        <Button variant="ghost" icon={FaEye} onClick={() => handleOpenDetails(product)}>View details</Button>
      </div>
    </article>
  );

  return (
    <>
      <GlobalStyles />
      <div className="admin-market-module" style={styles.pageWrapper}>
        <div style={styles.container}>
          {/* STATS */}
          <div style={styles.statsGrid}>
            <div className="admin-module-stat" style={styles.statCard}>
              <div style={styles.statIconBox}>
                <FaShoppingBasket />
              </div>
              <div style={styles.statContent}>
                <div style={styles.statLabel}>Total Products</div>
                <div style={styles.statValue}>{products.length}</div>
              </div>
            </div>

            <div style={styles.statCard}>
              <div style={styles.statIconBox}>
                <FaLeaf />
              </div>
              <div style={styles.statContent}>
                <div style={styles.statLabel}>Farm Products</div>
                <div style={styles.statValue}>
                  {stats.farmProducts}
                </div>
              </div>
            </div>

            <div style={styles.statCard}>
              <div style={styles.statIconBox}>
                <FaStore />
              </div>
              <div style={styles.statContent}>
                <div style={styles.statLabel}>Retail Products</div>
                <div style={styles.statValue}>
                  {products.length - stats.farmProducts}
                </div>
              </div>
            </div>

            <div style={styles.statCard}>
              <div style={styles.statIconBox}>
                <FaUsers />
              </div>
              <div style={styles.statContent}>
                <div style={styles.statLabel}>Sellers</div>
                <div style={styles.statValue}>{stats.sellers}</div>
              </div>
            </div>
          </div>

          {/* TOOLBAR & FILTERS */}
          <div style={styles.toolbar}>
            <div style={styles.toolbarTop}>
              <div style={styles.searchContainer}>
                <FaSearch style={styles.searchIcon} />
                <input
                  type="text"
                  aria-label="Search marketplace products"
                  placeholder="Search products or descriptions..."
                  value={searchTerm}
                  onChange={(e) => {
                    setSearchTerm(e.target.value);
                    setCurrentPage(1);
                  }}
                  style={styles.searchInput}
                />
              </div>

              <div style={{ display: "flex", gap: "12px" }}>
                <Button
                  variant={isFilterOpen ? "primary" : "secondary"}
                  icon={FaFilter}
                  onClick={() => setIsFilterOpen(!isFilterOpen)}
                >
                  Filters
                </Button>
                <Button
                  variant="ghost"
                  icon={FaSync}
                  onClick={() => setRefreshCount((count) => count + 1)}
                >
                  Refresh
                </Button>
              </div>
            </div>

            {isFilterOpen && (
              <div style={styles.filterPanel}>
                <div style={styles.filterGroup}>
                  <label htmlFor="marketplace-product-type" style={styles.label}>Product Type</label>
                  <select
                    id="marketplace-product-type"
                    style={styles.selectInput}
                    value={filterType}
                    onChange={(e) => {
                      setFilterType(e.target.value);
                      setCurrentPage(1);
                    }}
                  >
                    <option value="all">All Products</option>
                    <option value="farm">Farm Only</option>
                    <option value="retail">Retail Only</option>
                  </select>
                </div>
              </div>
            )}
          </div>

          <RecordViewBar title="Product listings" count={loading || loadError ? undefined : paginatedProducts.length} view={view} onChange={setView}>
            <label className="admin-product-sort">
              Sort by
              <select value={sortConfig.key + ":" + sortConfig.direction} onChange={(event) => {
                const [key, direction] = event.target.value.split(":");
                setSortConfig({ key, direction });
              }}>
                {productColumns.map(([key, label]) => (
                  <optgroup key={key} label={label}>
                    <option value={key + ":asc"}>{label} ascending</option>
                    <option value={key + ":desc"}>{label} descending</option>
                  </optgroup>
                ))}
              </select>
            </label>
          </RecordViewBar>
          <div className="admin-module-table" style={styles.tableCard}>
            {loading ? (
              <div className="admin-product-state" role="status"><div style={styles.spinner} />Loading products…</div>
            ) : loadError ? (
              <div className="admin-product-state" role="alert">
                Unable to load marketplace listings. Use Refresh to try again.
              </div>
            ) : sortedProducts.length === 0 ? (
              <div style={styles.emptyState}>
                <FaShoppingBasket size={36} aria-hidden="true" />
                <h3>No products found</h3>
                <p>Try adjusting your search or product type filter.</p>
              </div>
            ) : view === "grid" ? (
              <div className="admin-product-grid admin-records" data-view={view}>{paginatedProducts.map(renderCard)}</div>
            ) : (
              <div style={styles.tableWrapper}>
                <table className="admin-records" data-view={view} style={styles.table}>
                  <thead style={styles.thead}>
                    <tr>
                      {productColumns.map(([key, label]) => (
                        <th key={key} scope="col" style={styles.th}
                          aria-sort={sortConfig.key === key ? (sortConfig.direction === "asc" ? "ascending" : "descending") : undefined}>
                          <button className="admin-product-column" type="button" onClick={() => handleSort(key)}>
                            {label}{getSortIcon(key)}
                          </button>
                        </th>
                      ))}
                      <th scope="col" style={styles.th}>Actions</th>
                    </tr>
                  </thead>
                  <tbody>{paginatedProducts.map(renderRow)}</tbody>
                </table>
              </div>
            )}

            {/* Pagination */}
            {!loading && !loadError && sortedProducts.length > 0 && (
              <div style={styles.paginationBar}>
                <div style={{ fontSize: "0.9rem", color: THEME.textMuted }}>
                  Showing <b>{(currentPage - 1) * itemsPerPage + 1}</b> to{" "}
                  <b>
                    {Math.min(
                      currentPage * itemsPerPage,
                      sortedProducts.length,
                    )}
                  </b>{" "}
                  of <b>{sortedProducts.length}</b> results
                </div>
                <div style={styles.pageControls}>
                  <button
                    style={{
                      ...styles.pageBtn,
                      opacity: currentPage === 1 ? 0.5 : 1,
                    }}
                    type="button"
                    aria-label="Previous products page"
                    onClick={() => setCurrentPage((p) => Math.max(1, p - 1))}
                    disabled={currentPage === 1}
                  >
                    <FaChevronLeft size={12} />
                  </button>
                  <span style={{ fontSize: "0.9rem", fontWeight: 600 }}>
                    {currentPage} / {totalPages}
                  </span>
                  <button
                    style={{
                      ...styles.pageBtn,
                      opacity: currentPage === totalPages ? 0.5 : 1,
                    }}
                    type="button"
                    aria-label="Next products page"
                    onClick={() =>
                      setCurrentPage((p) => Math.min(totalPages, p + 1))
                    }
                    disabled={currentPage === totalPages}
                  >
                    <FaChevronRight size={12} />
                  </button>
                </div>
              </div>
            )}
          </div>
        </div>
      </div>

      {/* Detail Modal */}
      <ProductDetailsModal
        isOpen={!!selectedProductId}
        onClose={handleCloseDetails}
        product={selectedProductData}
        loading={detailsLoading}
      />
    </>
  );
};

export default MarketPlaceManagement;
