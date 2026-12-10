import { RecordViewBar, useRecordView } from "./admin/RecordView";
import "./retailManager.css";
import React, {
  useEffect,
  useState,
  useCallback,
  useMemo,
  useRef,
} from "react";
import { axiosInstance } from "../api/login";
import { usePublishingTerms } from "./publishingTerms";
import {
  X,
  ArrowLeft,
  MapPin,
  Search,
  Plus,
  Edit,
  Store,
  ShieldCheck,
  CheckCircle,
  AlertCircle,
  CheckSquare,
  Package,
  IndianRupee,
  Image as ImageIcon,
  Trash2,
  RefreshCw,
  Database,
  UserPlus,
} from "lucide-react";
import { resolveServerUrl, SERVER_ADDR } from "../constant";

const apiBase = `${SERVER_ADDR}/api/retail`;
const imageUploadBase = `${SERVER_ADDR}/api`;

function getPreviewUrl(imagePath) {
  const value = imagePath?.trim();
  if (!value || value.toLowerCase() === "no-image") return null;
  try {
    const url = resolveServerUrl(value);
    return ["https:", "http:"].includes(url.protocol) ? url.href : null;
  } catch {
    return null;
  }
}

function ListingImageField({ id, label, savedUrl, file, onFileChange, uploading }) {
  const input = useRef(null);
  const [localPreview, setLocalPreview] = useState(null);
  const [failedSrc, setFailedSrc] = useState(null);

  useEffect(() => {
    if (!file) {
      input.current.value = "";
      setLocalPreview(null);
      return;
    }

    const src = URL.createObjectURL(file);
    setLocalPreview({ file, src });
    return () => URL.revokeObjectURL(src);
  }, [file]);

  const src = file ? (localPreview?.file === file ? localPreview.src : null) : savedUrl;
  const failed = Boolean(src && src === failedSrc);
  const message = failed
    ? (file ? "This file could not be previewed." : "Saved image unavailable. Choose a replacement.")
    : (file ? "New image" : savedUrl ? "Current image" : "No image on file");

  return (
    <div className="ag-input-group retail-image-field">
      <label htmlFor={id}>{label}</label>
      <div className="retail-image-picker">
        <div className="retail-image-thumbnail">
          {src && !failed
            ? <img src={src} alt={`${label} preview`} onError={() => setFailedSrc(src)} />
            : <ImageIcon size={23} aria-hidden="true" />}
        </div>
        <div className="retail-image-control">
          <input
            ref={input}
            id={id}
            type="file"
            accept="image/jpeg,image/png,.jpg,.jpeg,.png"
            aria-describedby={`${id}-status`}
            onChange={(event) => onFileChange(event.target.files?.[0] || null)}
          />
          <small id={`${id}-status`} role="status">{uploading ? "Uploading image…" : message}</small>
        </div>
      </div>
    </div>
  );
}

const businessTypeOptions = [
  { value: "fertilizer", label: "Fertilizer" },
  { value: "seeds", label: "Seeds" },
  { value: "tool", label: "Tools" },
  { value: "pesticide", label: "Pesticides" },
  { value: "all", label: "All Agri Inputs" },
];

const productCategoryOptions = [
  { value: "fertilizer", label: "Fertilizer" },
  { value: "seeds", label: "Seeds" },
  { value: "pesticides", label: "Pesticides" },
  { value: "tools", label: "Tool / Equipment" },
];

const unitOptions = [
  { value: "kg", label: "kg" },
  { value: "litre", label: "Litre" },
  { value: "piece", label: "Piece" },
  { value: "box", label: "Box" },
  { value: "bag", label: "Bag" },
];

const RetailManager = () => {
  const [view, setView] = useRecordView("retailers", "list");
  const { publish, termsDialog } = usePublishingTerms();
  // ---------------- RETAILERS ----------------
  const [retailers, setRetailers] = useState([]);
  const [loadingRetailers, setLoadingRetailers] = useState(true);
  const [retailersLoadFailed, setRetailersLoadFailed] = useState(false);
  const [searchTerm, setSearchTerm] = useState("");
  const [selectedRetailer, setSelectedRetailer] = useState(null);

  // --------------- RETAILER FORM (existing - user_id based) -------------
  const [isFormVisible, setIsFormVisible] = useState(false);
  const [isEdit, setIsEdit] = useState(false);
  const [form, setForm] = useState({
    retailer_id: "",
    user_id: "",
    shop_name: "",
    shop_address: "",
    gst_number: "",
    business_type: "",
    license_number: "",
    latitude: "",
    longitude: "",
    shop_number: "",
    is_verified: false,
  });

  const [shopImageFile, setShopImageFile] = useState(null);
  const [savedShopImageUrl, setSavedShopImageUrl] = useState(null);
  const [shopImageUploading, setShopImageUploading] = useState(false);

  // --------------- ADMIN FORM (new - phone_number based) ----------------
  const [isAdminFormVisible, setIsAdminFormVisible] = useState(false);
  const [adminFormLoading, setAdminFormLoading] = useState(false);
  const [adminForm, setAdminForm] = useState({
    phone_number: "",
    shop_name: "",
    shop_address: "",
    gst_number: "",
    business_type: "",
    license_number: "",
    latitude: "",
    longitude: "",
    shop_number: "",
  });

  // ---------------- PRODUCTS -----------------
  const [products, setProducts] = useState([]);
  const [loadingProducts, setLoadingProducts] = useState(false);
  const [productsLoadFailed, setProductsLoadFailed] = useState(false);
  const [isProductEditorOpen, setIsProductEditorOpen] = useState(false);
  const [productForm, setProductForm] = useState({
    product_id: "",
    category: "",
    product_name: "",
    brand: "",
    price: "",
    unit: "",
    stock_qty: "",
    description: "",
    is_active: true,
  });
  const [isProductEdit, setIsProductEdit] = useState(false);
  const [productImageFile, setProductImageFile] = useState(null);
  const [savedProductImageUrl, setSavedProductImageUrl] = useState(null);
  const [productImageUploading, setProductImageUploading] = useState(false);

  // --------------- GLOBAL STATE --------------
  const [statusMsg, setStatusMsg] = useState("");
  const [errorMsg, setErrorMsg] = useState("");
  const [productToDelete, setProductToDelete] = useState(null);
  const [deletingProduct, setDeletingProduct] = useState(false);
  const [loadingAggregate, setLoadingAggregate] = useState(false);

  const formSectionRef = useRef(null);
  const adminFormRef = useRef(null);
  const searchRef = useRef(null);
  const catalogTitleRef = useRef(null);
  const productEditorTitleRef = useRef(null);
  const deleteDialogRef = useRef(null);
  const selectedRetailerId = useRef(null);
  const productRequest = useRef(0);
  const access_token = localStorage.getItem("access_token");

  // --------------- STATS ---------------------
  const stats = useMemo(
    () => ({
      total: retailers.length,
      verified: retailers.filter((r) => r.is_verified).length,
      unverified: retailers.filter((r) => !r.is_verified).length,
    }),
    [retailers],
  );

  const authHeader = useMemo(
    () => ({
      headers: {
        Authorization: `Bearer ${access_token}`,
      },
    }),
    [access_token],
  );

  // ========== API OPERATIONS ==========

  const fetchRetailers = useCallback(async () => {
    setLoadingRetailers(true);
    setRetailersLoadFailed(false);
    setErrorMsg("");
    if (!access_token) {
      setRetailersLoadFailed(true);
      setErrorMsg("Unauthorized: Please log in again.");
      setLoadingRetailers(false);
      return;
    }
    try {
      const res = await axiosInstance.get(
        `${apiBase}/allretailers`,
        authHeader,
      );
      const data = res.data || [];
      const processed = data.map((r) => {
        let created = "Not Set";
        if (r.created_at) {
          const d = new Date(r.created_at);
          created = d.toLocaleDateString("en-GB", {
            day: "2-digit",
            month: "short",
            year: "numeric",
          });
        }
        return { ...r, formatted_created_at: created };
      });
      setRetailers(processed);
    } catch (err) {
      setRetailersLoadFailed(true);
      setErrorMsg(
        "Failed to fetch retailers: " +
          (err.response?.data?.message || err.message),
      );
    } finally {
      setLoadingRetailers(false);
    }
  }, [access_token, authHeader]);

  const fetchSingleRetailer = useCallback(
    async (retailer_id) => {
      if (!retailer_id) return;
      setErrorMsg("");
      try {
        const res = await axiosInstance.get(
          `${apiBase}/getretail/${retailer_id}`,
          authHeader,
        );
        const r = res.data;
        let created = "Not Set";
        if (r.created_at) {
          const d = new Date(r.created_at);
          created = d.toLocaleDateString("en-GB", {
            day: "2-digit",
            month: "short",
            year: "numeric",
          });
        }
        setSelectedRetailer((current) => current?.retailer_id === retailer_id
          ? { ...current, ...r, formatted_created_at: created }
          : current);
      } catch (err) {
        if (selectedRetailerId.current !== retailer_id) return;
        setErrorMsg(
          "Failed to fetch retailer details: " +
            (err.response?.data?.message || err.message),
        );
      }
    },
    [authHeader],
  );

  const fetchProductsForRetailer = useCallback(
    async (retailer_id) => {
      if (selectedRetailerId.current !== retailer_id) return;
      const request = ++productRequest.current;
      const isCurrent = () => productRequest.current === request &&
        selectedRetailerId.current === retailer_id;
      setLoadingProducts(true);
      setProductsLoadFailed(false);
      try {
        const res = await axiosInstance.get(
          `${apiBase}/getproducts/retailer/${retailer_id}`,
          authHeader,
        );
        if (isCurrent()) setProducts(res.data || []);
      } catch {
        if (isCurrent()) setProductsLoadFailed(true);
      } finally {
        if (isCurrent()) setLoadingProducts(false);
      }
    },
    [authHeader],
  );

  const fetchRetailersWithProducts = useCallback(async () => {
    setLoadingAggregate(true);
    setErrorMsg("");
    try {
      const res = await axiosInstance.get(
        `${apiBase}/retailers-with-products`,
        authHeader,
      );
      const list = res.data || [];
      const processed = list.map((r) => {
        let created = "Not Set";
        if (r.created_at) {
          const d = new Date(r.created_at);
          created = d.toLocaleDateString("en-GB", {
            day: "2-digit",
            month: "short",
            year: "numeric",
          });
        }
        return { ...r, formatted_created_at: created };
      });
      setRetailers(processed);
      setRetailersLoadFailed(false);
      if (processed.length > 0) {
        selectedRetailerId.current = processed[0].retailer_id;
        setSelectedRetailer(processed[0]);
        setProducts(processed[0].products || []);
      }
      setStatusMsg("Loaded retailers with products in a single call.");
    } catch (err) {
      setErrorMsg(
        "Failed to fetch aggregate retailers: " +
          (err.response?.data?.message || err.message),
      );
    } finally {
      setLoadingAggregate(false);
    }
  }, [authHeader]);

  const uploadShopImage = useCallback(
    async (retailer_id) => {
      if (!shopImageFile || !retailer_id) return null;
      setShopImageUploading(true);
      setErrorMsg("");
      try {
        const fd = new FormData();
        fd.append("retailer_id", retailer_id);
        fd.append("image", shopImageFile);
        const res = await publish(
          "POST",
          `${imageUploadBase}/shop-images/upload`,
          fd,
          {
            headers: {
              Authorization: `Bearer ${access_token}`,
              "Content-Type": "multipart/form-data",
            },
          },
        );
        return res.data?.image_id || null;
      } catch (err) {
        setErrorMsg(
          "Shop image upload failed: " +
            (err.response?.data?.error || err.response?.data?.message || err.message),
        );
        return null;
      } finally {
        setShopImageUploading(false);
      }
    },
    [shopImageFile, access_token, publish],
  );

  const uploadProductImage = useCallback(
    async (product_id) => {
      if (!productImageFile || !product_id) return null;
      setProductImageUploading(true);
      setErrorMsg("");
      try {
        const fd = new FormData();
        fd.append("product_id", product_id);
        fd.append("image", productImageFile);
        const res = await publish(
          "POST",
          `${imageUploadBase}/product-images/upload`,
          fd,
          {
            headers: {
              Authorization: `Bearer ${access_token}`,
              "Content-Type": "multipart/form-data",
            },
          },
        );
        return res.data?.image_id || null;
      } catch (err) {
        setErrorMsg(
          "Product image upload failed: " +
            (err.response?.data?.message || err.message),
        );
        return null;
      } finally {
        setProductImageUploading(false);
      }
    },
    [productImageFile, access_token, publish],
  );

  // ========== EFFECTS ==========

  const resetProductForm = useCallback(() => {
    setProductForm({
      product_id: "",
      category: "",
      product_name: "",
      brand: "",
      price: "",
      unit: "",
      stock_qty: "",
      description: "",
      is_active: true,
    });
    setIsProductEdit(false);
    setProductImageFile(null);
    setSavedProductImageUrl(null);
  }, []);

  useEffect(() => {
    fetchRetailers();
  }, [fetchRetailers]);

  useEffect(() => {
    if (selectedRetailer?.retailer_id) {
      resetProductForm();
      setIsProductEditorOpen(false);
      catalogTitleRef.current?.focus();
    }
  }, [selectedRetailer?.retailer_id, resetProductForm]);

  useEffect(() => {
    if (selectedRetailer?.retailer_id) {
      fetchSingleRetailer(selectedRetailer.retailer_id);
      fetchProductsForRetailer(selectedRetailer.retailer_id);
    }
  }, [
    selectedRetailer?.retailer_id,
    fetchSingleRetailer,
    fetchProductsForRetailer,
  ]);

  useEffect(() => {
    if (isProductEditorOpen) productEditorTitleRef.current?.focus();
  }, [isProductEditorOpen]);

  useEffect(() => {
    if (productToDelete && !deleteDialogRef.current.open) deleteDialogRef.current.showModal();
  }, [productToDelete]);

  // ========== HANDLERS: EXISTING RETAILER FORM ==========

  const handleChange = (e) =>
    setForm({ ...form, [e.target.name]: e.target.value });

  const handleCheckboxChange = (e) =>
    setForm({ ...form, [e.target.name]: e.target.checked });

  const resetForm = (showForm = true) => {
    setForm({
      retailer_id: "",
      user_id: "",
      shop_name: "",
      shop_address: "",
      gst_number: "",
      business_type: "",
      license_number: "",
      latitude: "",
      longitude: "",
      shop_number: "",
      is_verified: false,
    });
    setIsEdit(false);
    setErrorMsg("");
    setStatusMsg("");
    setIsFormVisible(showForm);
    setShopImageFile(null);
    setSavedShopImageUrl(null);
  };

  const handleAddNewRetailer = () => {
    if (isFormVisible && !isEdit) {
      setIsFormVisible(false);
    } else {
      resetForm(true);
      setIsAdminFormVisible(false);
      setTimeout(() => {
        formSectionRef.current?.scrollIntoView({
          behavior: "smooth",
          block: "start",
        });
      }, 100);
    }
  };

  const handleSubmit = async (e) => {
    e.preventDefault();
    setStatusMsg("");
    setErrorMsg("");
    try {
      if (!form.user_id) {
        setErrorMsg("User ID is required.");
        return;
      }
      if (isEdit) {
        await publish(
          "PUT",
          `${apiBase}/updateretailers/${form.retailer_id}`,
          {
            shop_name: form.shop_name,
            shop_address: form.shop_address,
            gst_number: form.gst_number,
            business_type: form.business_type,
            license_number: form.license_number,
            latitude: form.latitude || null,
            longitude: form.longitude || null,
            shop_number: form.shop_number || null,
            is_verified: form.is_verified,
          },
          authHeader,
        );
        if (shopImageFile) {
          if (!await uploadShopImage(form.retailer_id)) return;
        }
        setStatusMsg("Retailer updated successfully.");
      } else {
        const res = await publish(
          "POST",
          `${apiBase}/createretailers`,
          {
            user_id: form.user_id,
            shop_name: form.shop_name,
            shop_address: form.shop_address,
            gst_number: form.gst_number,
            business_type: form.business_type,
            license_number: form.license_number,
            latitude: form.latitude || null,
            longitude: form.longitude || null,
            shop_number: form.shop_number || null,
          },
          authHeader,
        );
        const createdId = res.data?.retailer_id;
        if (createdId && shopImageFile) {
          setForm((draft) => ({ ...draft, retailer_id: createdId }));
          setIsEdit(true);
          if (!await uploadShopImage(createdId)) return;
        }
        setStatusMsg("Retailer created successfully.");
      }
      fetchRetailers();
      setIsFormVisible(false);
    } catch (err) {
      setErrorMsg(
        err?.response?.data?.message ||
          "Operation failed. Please check inputs.",
      );
    }
  };

  const handleEdit = (r) => {
    setForm({
      retailer_id: r.retailer_id,
      user_id: r.user_id,
      shop_name: r.shop_name || "",
      shop_address: r.shop_address || "",
      gst_number: r.gst_number || "",
      business_type: r.business_type || "",
      license_number: r.license_number || "",
      latitude: r.latitude || "",
      longitude: r.longitude || "",
      shop_number: r.shop_number || "",
      is_verified: !!r.is_verified,
    });
    setIsEdit(true);
    setIsFormVisible(true);
    setIsAdminFormVisible(false);
    setShopImageFile(null);
    setSavedShopImageUrl(getPreviewUrl(r.shop_image_url));
    window.scrollTo({ top: 0, behavior: "smooth" });
  };

  const handleRetailerCardClick = (r) => {
    if (selectedRetailerId.current === r.retailer_id) {
      catalogTitleRef.current?.focus();
      return;
    }
    selectedRetailerId.current = r.retailer_id;
    setProducts([]);
    setLoadingProducts(true);
    setErrorMsg("");
    setStatusMsg("");
    setSelectedRetailer(r);
  };

  const handleBackToDirectory = () => {
    selectedRetailerId.current = null;
    productRequest.current++;
    setSelectedRetailer(null);
    setIsProductEditorOpen(false);
    requestAnimationFrame(() => searchRef.current?.focus());
  };

  // ========== HANDLERS: ADMIN FORM (phone_number based) ==========

  const handleAdminFormChange = (e) =>
    setAdminForm({ ...adminForm, [e.target.name]: e.target.value });

  const resetAdminForm = () => {
    setAdminForm({
      phone_number: "",
      shop_name: "",
      shop_address: "",
      gst_number: "",
      business_type: "",
      license_number: "",
      latitude: "",
      longitude: "",
      shop_number: "",
    });
    setErrorMsg("");
    setStatusMsg("");
  };

  const handleToggleAdminForm = () => {
    if (isAdminFormVisible) {
      setIsAdminFormVisible(false);
    } else {
      setIsAdminFormVisible(true);
      setIsFormVisible(false);
      resetAdminForm();
      setTimeout(() => {
        adminFormRef.current?.scrollIntoView({
          behavior: "smooth",
          block: "start",
        });
      }, 100);
    }
  };

  const handleAdminSubmit = async (e) => {
    e.preventDefault();
    setStatusMsg("");
    setErrorMsg("");

    if (!adminForm.phone_number.trim()) {
      setErrorMsg("Phone number is required.");
      return;
    }
    if (adminForm.phone_number.trim().length < 10) {
      setErrorMsg("Enter a valid 10-digit phone number.");
      return;
    }
    if (!adminForm.shop_name.trim()) {
      setErrorMsg("Shop name is required.");
      return;
    }

    setAdminFormLoading(true);
    try {
      const res = await publish(
        "POST",
        `${apiBase}/createretailersadmin`,
        {
          phone_number: adminForm.phone_number.trim(),
          shop_name: adminForm.shop_name,
          shop_address: adminForm.shop_address,
          gst_number: adminForm.gst_number,
          business_type: adminForm.business_type,
          license_number: adminForm.license_number,
          latitude: adminForm.latitude ? parseFloat(adminForm.latitude) : null,
          longitude: adminForm.longitude
            ? parseFloat(adminForm.longitude)
            : null,
          shop_number: adminForm.shop_number || null,
        },
        authHeader,
      );
      setStatusMsg(
        `✅ Retailer created! Retailer ID: ${res.data?.retailer_id} for user ${res.data?.phone_number}`,
      );
      resetAdminForm();
      fetchRetailers();
      setIsAdminFormVisible(false);
    } catch (err) {
      const msg = err?.response?.data?.message || "Failed to create retailer.";
      // Handle specific backend errors
      if (err?.response?.status === 404) {
        setErrorMsg(
          `❌ No user found with phone number: ${adminForm.phone_number}`,
        );
      } else if (err?.response?.status === 409) {
        setErrorMsg(`⚠️ A retailer already exists for this phone number.`);
      } else {
        setErrorMsg(msg);
      }
    } finally {
      setAdminFormLoading(false);
    }
  };

  // ========== HANDLERS: PRODUCTS ==========

  const handleProductChange = (e) => {
    const { name, value } = e.target;
    setProductForm((prev) => ({ ...prev, [name]: value }));
  };

  const handleProductCheckboxChange = (e) => {
    const { name, checked } = e.target;
    setProductForm((prev) => ({ ...prev, [name]: checked }));
  };

  const handleEditProduct = (p) => {
    setProductForm({
      product_id: p.product_id,
      category: p.category || "",
      product_name: p.product_name || "",
      brand: p.brand || "",
      price: p.price ?? "",
      unit: p.unit || "",
      stock_qty: p.stock_qty ?? "",
      description: p.description || "",
      is_active: !!p.is_active,
    });
    setIsProductEdit(true);
    setProductImageFile(null);
    setSavedProductImageUrl(getPreviewUrl(p.product_image_url));
    setIsProductEditorOpen(true);
  };

  const handleProductSubmit = async (e) => {
    e.preventDefault();
    setStatusMsg("");
    setErrorMsg("");
    if (!selectedRetailer?.retailer_id) {
      setErrorMsg("Select a retailer before adding products.");
      return;
    }
    try {
      if (isProductEdit) {
        await publish(
          "PUT",
          `${apiBase}/updateproducts/${productForm.product_id}`,
          {
            category: productForm.category || null,
            product_name: productForm.product_name || null,
            brand: productForm.brand || null,
            price:
              productForm.price !== "" ? parseFloat(productForm.price) : null,
            unit: productForm.unit || null,
            stock_qty:
              productForm.stock_qty !== ""
                ? parseFloat(productForm.stock_qty)
                : null,
            description: productForm.description || null,
            is_active: productForm.is_active,
          },
          authHeader,
        );
        if (productImageFile) {
          if (!await uploadProductImage(productForm.product_id)) return;
        }
        setStatusMsg("Product updated successfully.");
      } else {
        const res = await publish(
          "POST",
          `${apiBase}/createproducts`,
          {
            retailer_id: selectedRetailer.retailer_id,
            category: productForm.category,
            product_name: productForm.product_name,
            brand: productForm.brand,
            price:
              productForm.price !== "" ? parseFloat(productForm.price) : null,
            unit: productForm.unit,
            stock_qty:
              productForm.stock_qty !== ""
                ? parseFloat(productForm.stock_qty)
                : 0,
            description: productForm.description,
          },
          authHeader,
        );
        const createdProductId = res.data?.product_id;
        if (createdProductId && productImageFile) {
          setProductForm((draft) => ({ ...draft, product_id: createdProductId }));
          setIsProductEdit(true);
          if (!await uploadProductImage(createdProductId)) return;
        }
        setStatusMsg("Product added successfully.");
      }
      await fetchProductsForRetailer(selectedRetailer.retailer_id);
      if (selectedRetailerId.current === selectedRetailer.retailer_id) {
        resetProductForm();
        setIsProductEditorOpen(false);
        catalogTitleRef.current?.focus();
      }
    } catch (err) {
      setErrorMsg(err?.response?.data?.message || "Product operation failed.");
    }
  };

  const handleToggleProductStatus = async (p) => {
    setErrorMsg("");
    try {
      await publish(
        "POST",
        `${apiBase}/products/${p.product_id}/toggle-status`,
        {},
        authHeader,
      );
      await fetchProductsForRetailer(selectedRetailer.retailer_id);
    } catch (err) {
      setErrorMsg(
        err?.response?.data?.message || "Failed to update product status.",
      );
    }
  };

  const confirmDeleteProduct = (p) => {
    setProductToDelete(p);
  };

  const handleDeleteProduct = async () => {
    if (!productToDelete || deletingProduct) return;
    setDeletingProduct(true);
    setErrorMsg("");
    try {
      await axiosInstance.delete(
        `${apiBase}/deleteproducts/${productToDelete.product_id}`,
        authHeader,
      );
      await fetchProductsForRetailer(selectedRetailer.retailer_id);
      setStatusMsg("Product deleted.");
    } catch (err) {
      setErrorMsg(err?.response?.data?.message || "Failed to delete product.");
    } finally {
      setDeletingProduct(false);
      deleteDialogRef.current?.close();
    }
  };

  // ========== FILTERING ==========

  const filteredRetailers = useMemo(() => {
    return retailers.filter((r) => {
      const term = searchTerm.trim().toLowerCase();
      return (
        (r.shop_name || "").toLowerCase().includes(term) ||
        (r.name || "").toLowerCase().includes(term) ||
        (r.gst_number || "").toLowerCase().includes(term)
      );
    });
  }, [retailers, searchTerm]);

  const firstLetter = (text) =>
    (text || "").trim().charAt(0).toUpperCase() || "R";

  return (
    <>
      {termsDialog}
      <div className="retail-workspace">
        <section className="retail-overview" aria-label="Retailer overview">
          <dl className="retail-metrics">
            {[
              { label: "Total retailers", value: stats.total, Icon: Store },
              { label: "Verified", value: stats.verified, Icon: ShieldCheck },
              { label: "Pending verification", value: stats.unverified, Icon: AlertCircle },
            ].map(({ label, value, Icon }) => (
              <div className="retail-metric" key={label}>
                <dt><Icon size={18} aria-hidden="true" />{label}</dt>
                <dd>{loadingRetailers ? "—" : value.toLocaleString()}</dd>
              </div>
            ))}
          </dl>
          <div className="retail-create-actions">
            <button
              className="btn-outlined"
              type="button"
              onClick={handleToggleAdminForm}
              aria-expanded={isAdminFormVisible}
            >
              <UserPlus size={16} />
              Add by phone
            </button>
            <button
              className="btn-ag"
              type="button"
              onClick={handleAddNewRetailer}
              aria-expanded={isFormVisible && !isEdit}
            >
              <Plus size={16} />
              Add retailer
            </button>
          </div>
        </section>

        {/* ========== ALERTS ========== */}
        {statusMsg && (
          <div className="ag-alert success" role="status">
            <CheckCircle size={18} />
            <span>{statusMsg}</span>
          </div>
        )}
        {errorMsg && (
          <div className="ag-alert error" role="alert">
            <AlertCircle size={18} />
            <span>{errorMsg}</span>
          </div>
        )}

        {/* ========== ADMIN FORM (Phone Number Based) ========== */}
        {isAdminFormVisible && (
          <section ref={adminFormRef} className="ag-admin-form-container">
            <div className="ag-form-header">
              <div>
                <h2>
                  <UserPlus size={20} />
                  Create retailer by phone number
                </h2>
                <small>
                  Look up an existing user by their registered phone number and
                  onboard them as a retailer.
                </small>
              </div>
              <button
                type="button"
                className="btn-ag cancel"
                onClick={() => setIsAdminFormVisible(false)}
              >
                <X size={16} />
                Close
              </button>
            </div>

            <form onSubmit={handleAdminSubmit}>
              <div className="ag-form-grid">
                <div className="ag-input-group">
                  <label htmlFor="retail-phone-phone_number">Phone number</label>
                  <input id="retail-phone-phone_number"
                    type="tel"
                    name="phone_number"
                    placeholder="9876543210"
                    value={adminForm.phone_number}
                    onChange={handleAdminFormChange}
                    maxLength={15}
                    required
                  />
                </div>

                <div className="ag-input-group">
                  <label htmlFor="retail-phone-shop_name">Shop name</label>
                  <input id="retail-phone-shop_name"
                    type="text"
                    name="shop_name"
                    placeholder="Sri Amman Agro Centre"
                    value={adminForm.shop_name}
                    onChange={handleAdminFormChange}
                    required
                  />
                </div>

                <div className="ag-input-group">
                  <label htmlFor="retail-phone-shop_address">Shop address</label>
                  <input id="retail-phone-shop_address"
                    type="text"
                    name="shop_address"
                    placeholder="Main road, village, district"
                    value={adminForm.shop_address}
                    onChange={handleAdminFormChange}
                  />
                </div>

                <div className="ag-input-group">
                  <label htmlFor="retail-phone-gst_number">GST number</label>
                  <input id="retail-phone-gst_number"
                    type="text"
                    name="gst_number"
                    placeholder="33ABCDE1234F1Z5"
                    value={adminForm.gst_number}
                    onChange={handleAdminFormChange}
                  />
                </div>

                <div className="ag-input-group">
                  <label htmlFor="retail-phone-license_number">License number</label>
                  <input id="retail-phone-license_number"
                    type="text"
                    name="license_number"
                    placeholder="TN-AGRO-12345"
                    value={adminForm.license_number}
                    onChange={handleAdminFormChange}
                  />
                </div>

                <div className="ag-input-group">
                  <label htmlFor="retail-phone-business_type">Business type</label>
                  <select id="retail-phone-business_type"
                    name="business_type"
                    value={adminForm.business_type}
                    onChange={handleAdminFormChange}
                  >
                    <option value="">Select...</option>
                    {businessTypeOptions.map((opt) => (
                      <option key={opt.value} value={opt.value}>
                        {opt.label}
                      </option>
                    ))}
                  </select>
                </div>

                <div className="ag-input-group">
                  <label htmlFor="retail-phone-shop_number">Shop number</label>
                  <input id="retail-phone-shop_number"
                    type="text"
                    name="shop_number"
                    placeholder="12A"
                    value={adminForm.shop_number}
                    onChange={handleAdminFormChange}
                  />
                </div>

                <div className="ag-input-group">
                  <label htmlFor="retail-phone-latitude">Latitude</label>
                  <input id="retail-phone-latitude"
                    type="number"
                    step="0.000001"
                    name="latitude"
                    placeholder="13.035650"
                    value={adminForm.latitude}
                    onChange={handleAdminFormChange}
                  />
                </div>

                <div className="ag-input-group">
                  <label htmlFor="retail-phone-longitude">Longitude</label>
                  <input id="retail-phone-longitude"
                    type="number"
                    step="0.000001"
                    name="longitude"
                    placeholder="80.158210"
                    value={adminForm.longitude}
                    onChange={handleAdminFormChange}
                  />
                </div>
              </div>

              <div className="ag-form-actions">
                <button
                  type="submit"
                  className="btn-ag admin-btn"
                  disabled={adminFormLoading}
                >
                  <UserPlus size={18} />
                  {adminFormLoading ? "Creating..." : "Create retailer"}
                </button>
                <button
                  type="button"
                  className="btn-outlined"
                  onClick={resetAdminForm}
                >
                  Reset form
                </button>
              </div>
            </form>
          </section>
        )}

        {/* ========== EXISTING RETAILER FORM (user_id based) ========== */}
        {isFormVisible && (
          <section ref={formSectionRef} className="ag-form-container">
            <div className="ag-form-header">
              <div>
                <h2>
                  <Store size={20} />
                  {isEdit ? "Edit retailer profile" : "Create new retailer"}
                </h2>
                <small>
                  Capture key shop information, link to user, and define
                  business type.
                </small>
              </div>
              <button
                type="button"
                className="btn-ag cancel"
                onClick={() => setIsFormVisible(false)}
              >
                <X size={16} />
                Close
              </button>
            </div>

            <form onSubmit={handleSubmit}>
              <div className="ag-form-grid">
                <div className="ag-input-group">
                  <label htmlFor="retail-shop-user_id">User ID (UUID)</label>
                  <input id="retail-shop-user_id"
                    type="text"
                    name="user_id"
                    placeholder="User ID from users_auth"
                    value={form.user_id}
                    onChange={handleChange}
                    disabled={isEdit}
                  />
                </div>

                <div className="ag-input-group">
                  <label htmlFor="retail-shop-shop_name">Shop name</label>
                  <input id="retail-shop-shop_name"
                    type="text"
                    name="shop_name"
                    placeholder="Sri Amman Agro Centre"
                    value={form.shop_name}
                    onChange={handleChange}
                  />
                </div>

                <div className="ag-input-group">
                  <label htmlFor="retail-shop-shop_address">Shop address</label>
                  <input id="retail-shop-shop_address"
                    type="text"
                    name="shop_address"
                    placeholder="Main road, village, district"
                    value={form.shop_address}
                    onChange={handleChange}
                  />
                </div>

                <div className="ag-input-group">
                  <label htmlFor="retail-shop-gst_number">GST number</label>
                  <input id="retail-shop-gst_number"
                    type="text"
                    name="gst_number"
                    placeholder="33ABCDE1234F1Z5"
                    value={form.gst_number}
                    onChange={handleChange}
                  />
                </div>

                <div className="ag-input-group">
                  <label htmlFor="retail-shop-license_number">License number</label>
                  <input id="retail-shop-license_number"
                    type="text"
                    name="license_number"
                    placeholder="TN-AGRO-12345"
                    value={form.license_number}
                    onChange={handleChange}
                  />
                </div>

                <div className="ag-input-group">
                  <label htmlFor="retail-shop-business_type">Business type</label>
                  <select id="retail-shop-business_type"
                    name="business_type"
                    value={form.business_type}
                    onChange={handleChange}
                  >
                    <option value="">Select...</option>
                    {businessTypeOptions.map((opt) => (
                      <option key={opt.value} value={opt.value}>
                        {opt.label}
                      </option>
                    ))}
                  </select>
                </div>

                <div className="ag-input-group">
                  <label htmlFor="retail-shop-shop_number">Shop number</label>
                  <input id="retail-shop-shop_number"
                    type="text"
                    name="shop_number"
                    placeholder="12A"
                    value={form.shop_number}
                    onChange={handleChange}
                  />
                </div>

                <div className="ag-input-group">
                  <label htmlFor="retail-shop-latitude">Latitude</label>
                  <input id="retail-shop-latitude"
                    type="number"
                    step="0.000001"
                    name="latitude"
                    placeholder="13.035650"
                    value={form.latitude}
                    onChange={handleChange}
                  />
                </div>

                <div className="ag-input-group">
                  <label htmlFor="retail-shop-longitude">Longitude</label>
                  <input id="retail-shop-longitude"
                    type="number"
                    step="0.000001"
                    name="longitude"
                    placeholder="80.158210"
                    value={form.longitude}
                    onChange={handleChange}
                  />
                </div>

                <div className="ag-input-group">
                  <div className="ag-checkbox-row">
                    <input
                      type="checkbox"
                      id="retail-is_verified" name="is_verified"
                      checked={form.is_verified}
                      onChange={handleCheckboxChange}
                    />
                    <label htmlFor="retail-is_verified">Mark as verified retailer</label>
                  </div>
                </div>

                <ListingImageField
                  key={form.retailer_id}
                  id="retail-shop-image"
                  label="Shop image"
                  savedUrl={savedShopImageUrl}
                  file={shopImageFile}
                  onFileChange={setShopImageFile}
                  uploading={shopImageUploading}
                />
              </div>

              <div className="ag-form-actions">
                <button type="submit" className="btn-ag">
                  <CheckSquare size={18} />
                  {isEdit ? "Save changes" : "Create retailer"}
                </button>
                <button
                  type="button"
                  className="btn-outlined"
                  onClick={() => resetForm(true)}
                >
                  Reset form
                </button>
              </div>
            </form>
          </section>
        )}

        <div className={"retail-layout" + (selectedRetailer ? " has-selection" : "")}>
          <section className="retail-directory" aria-label="Retailer directory">
            <div className="retail-directory-header">
              <RecordViewBar
                title="Retailer directory"
                count={loadingRetailers || retailersLoadFailed ? undefined : filteredRetailers.length}
                view={view}
                onChange={setView}
              />
              <div className="retail-directory-tools">
                <label className="retail-search">
                  <Search size={17} aria-hidden="true" />
                  <input
                    ref={searchRef}
                    type="search"
                    aria-label="Search retailers"
                    placeholder="Search shop, owner or GST number"
                    value={searchTerm}
                    onChange={(event) => setSearchTerm(event.target.value)}
                  />
                </label>
                <div className="retail-directory-actions">
                  <button
                    className="btn-outlined"
                    type="button"
                    onClick={fetchRetailers}
                    disabled={loadingRetailers || loadingAggregate}
                  >
                    <RefreshCw size={15} />
                    Refresh
                  </button>
                  <button
                    className="btn-outlined"
                    type="button"
                    onClick={fetchRetailersWithProducts}
                    disabled={loadingRetailers || loadingAggregate}
                  >
                    <Database size={15} />
                    {loadingAggregate ? "Loading products…" : "Load with products"}
                  </button>
                </div>
              </div>
            </div>

            {loadingRetailers ? (
              <div className="retail-state" role="status">
                <span className="retail-spinner" aria-hidden="true" />
                <p>Loading retailers…</p>
              </div>
            ) : retailersLoadFailed ? (
              <div className="retail-state">
                <AlertCircle size={24} aria-hidden="true" />
                <p>Retailers could not be loaded.</p>
                <button type="button" className="btn-outlined" onClick={fetchRetailers}>Try again</button>
              </div>
            ) : filteredRetailers.length === 0 ? (
              <div className="retail-state">
                <Store size={26} aria-hidden="true" />
                <p>{searchTerm.trim() ? "No retailers match your search." : "No retailers yet."}</p>
                {searchTerm && (
                  <button type="button" className="btn-outlined" onClick={() => setSearchTerm("")}>Clear search</button>
                )}
              </div>
            ) : (
              <ul className="retail-records" data-view={view}>
                {filteredRetailers.map((retailer) => (
                  <li
                    key={retailer.retailer_id}
                    className={"retail-record" + (selectedRetailer?.retailer_id === retailer.retailer_id ? " is-selected" : "")}
                  >
                    <div className="retail-record-identity">
                      <span className="retail-avatar" aria-hidden="true">{firstLetter(retailer.shop_name)}</span>
                      <div>
                        <h3>
                          <button
                            className="admin-record-title"
                            type="button"
                            aria-pressed={selectedRetailer?.retailer_id === retailer.retailer_id}
                            onClick={() => handleRetailerCardClick(retailer)}
                          >
                            {retailer.shop_name || "Unnamed retailer"}
                          </button>
                        </h3>
                        <p>{retailer.name || "Owner not listed"}</p>
                      </div>
                    </div>
                    <div className="retail-record-location">
                      <MapPin size={15} aria-hidden="true" />
                      <span>{retailer.shop_address || "Address not set"}</span>
                    </div>
                    <div className="retail-record-footer">
                      <span className={"retail-tag " + (retailer.is_verified ? "tag-positive" : "tag-pending")}>
                        {retailer.is_verified ? "Verified" : "Pending"}
                      </span>
                      <button
                        type="button"
                        className="btn-outlined retail-edit"
                        aria-label={"Edit " + (retailer.shop_name || "retailer")}
                        onClick={() => handleEdit(retailer)}
                      >
                        <Edit size={15} aria-hidden="true" />
                        Edit
                      </button>
                    </div>
                  </li>
                ))}
              </ul>
            )}
          </section>

          <section
            className={"retail-catalog" + (selectedRetailer ? "" : " is-empty")}
            aria-labelledby="retail-catalog-title"
          >
            {selectedRetailer ? (
              <>
                <div className="retail-shop">
                  <div className="retail-shop-actions">
                    <button type="button" className="retail-back" onClick={handleBackToDirectory}>
                      <ArrowLeft size={16} aria-hidden="true" />
                      Back to retailers
                    </button>
                    <button type="button" className="btn-outlined" onClick={() => handleEdit(selectedRetailer)}>
                      <Edit size={15} aria-hidden="true" />
                      Edit retailer
                    </button>
                  </div>
                  <div className="retail-record-identity">
                    <span className="retail-avatar" aria-hidden="true">{firstLetter(selectedRetailer.shop_name)}</span>
                    <div>
                      <div className="retail-shop-title">
                        <h2 id="retail-catalog-title" ref={catalogTitleRef} tabIndex={-1}>
                          {selectedRetailer.shop_name || "Unnamed retailer"}
                        </h2>
                        <span className={"retail-tag " + (selectedRetailer.is_verified ? "tag-positive" : "tag-pending")}>
                          {selectedRetailer.is_verified ? "Verified" : "Pending"}
                        </span>
                      </div>
                      <p>{selectedRetailer.shop_address || "Address not set"}</p>
                    </div>
                  </div>
                  <dl className="retail-shop-details">
                    {[
                      ["Owner", selectedRetailer.name],
                      ["Business type", businessTypeOptions.find(({ value }) => value === selectedRetailer.business_type)?.label || selectedRetailer.business_type],
                      ["GST number", selectedRetailer.gst_number],
                      ["License", selectedRetailer.license_number],
                      ["PIN code", selectedRetailer.pincode],
                      ["Onboarded", selectedRetailer.formatted_created_at],
                    ].filter(([, value]) => value).map(([label, value]) => (
                      <div key={label}><dt>{label}</dt><dd>{value}</dd></div>
                    ))}
                  </dl>
                </div>

                {isProductEditorOpen ? (
                  <section className="retail-product-editor" aria-labelledby="retail-product-editor-title">
                    <div className="retail-catalog-toolbar">
                      <h3 id="retail-product-editor-title" ref={productEditorTitleRef} tabIndex={-1}>
                        {isProductEdit ? "Edit product" : "Add product"}
                      </h3>
                      <button type="button" className="btn-outlined" onClick={() => {
                        resetProductForm();
                        setIsProductEditorOpen(false);
                        catalogTitleRef.current?.focus();
                      }}>
                        <X size={15} aria-hidden="true" />
                        Cancel
                      </button>
                    </div>
                    <form onSubmit={handleProductSubmit}>
                      <div className="ag-form-grid">
                        <div className="ag-input-group">
                          <label htmlFor="retail-product-category">Category</label>
                          <select id="retail-product-category"
                            name="category"
                            value={productForm.category}
                            onChange={handleProductChange}
                          >
                            <option value="">Select...</option>
                            {productCategoryOptions.map((opt) => (
                              <option key={opt.value} value={opt.value}>
                                {opt.label}
                              </option>
                            ))}
                          </select>
                        </div>
                        <div className="ag-input-group">
                          <label htmlFor="retail-product-product_name">Product name</label>
                          <input id="retail-product-product_name"
                            type="text"
                            name="product_name"
                            placeholder="DAP 18-46-0"
                            value={productForm.product_name}
                            onChange={handleProductChange}
                          />
                        </div>
                        <div className="ag-input-group">
                          <label htmlFor="retail-product-brand">Brand</label>
                          <input id="retail-product-brand"
                            type="text"
                            name="brand"
                            placeholder="IFFCO"
                            value={productForm.brand}
                            onChange={handleProductChange}
                          />
                        </div>
                        <div className="ag-input-group">
                          <label htmlFor="retail-product-price">Price</label>
                          <input id="retail-product-price"
                            type="number"
                            step="0.01"
                            name="price"
                            placeholder="65.00"
                            value={productForm.price}
                            onChange={handleProductChange}
                          />
                        </div>
                        <div className="ag-input-group">
                          <label htmlFor="retail-product-unit">Unit</label>
                          <select id="retail-product-unit"
                            name="unit"
                            value={productForm.unit}
                            onChange={handleProductChange}
                          >
                            <option value="">Select...</option>
                            {unitOptions.map((u) => (
                              <option key={u.value} value={u.value}>
                                {u.label}
                              </option>
                            ))}
                          </select>
                        </div>
                        <div className="ag-input-group">
                          <label htmlFor="retail-product-stock_qty">Stock quantity</label>
                          <input id="retail-product-stock_qty"
                            type="number"
                            step="0.01"
                            name="stock_qty"
                            placeholder="200"
                            value={productForm.stock_qty}
                            onChange={handleProductChange}
                          />
                        </div>
                        <div className="ag-input-group">
                          <label htmlFor="retail-product-description">Description</label>
                          <textarea id="retail-product-description"
                            name="description"
                            rows={3}
                            placeholder="High quality DAP fertilizer"
                            value={productForm.description}
                            onChange={handleProductChange}
                          />
                        </div>
                        <div className="ag-input-group">
                          <div className="ag-checkbox-row">
                            <input
                              type="checkbox"
                              id="retail-is_active" name="is_active"
                              checked={productForm.is_active}
                              onChange={handleProductCheckboxChange}
                            />
                            <label htmlFor="retail-is_active">Available in marketplace</label>
                          </div>
                        </div>
                        <ListingImageField
                          id="retail-product-image"
                          label="Product image"
                          savedUrl={savedProductImageUrl}
                          file={productImageFile}
                          onFileChange={setProductImageFile}
                          uploading={productImageUploading}
                        />
                      </div>

                      <div className="ag-form-actions">
                        <button type="submit" className="btn-ag">
                          {isProductEdit ? "Update product" : "Add product"}
                        </button>
                        <button
                          type="button"
                          className="btn-outlined"
                          onClick={(event) => {
                            event.currentTarget.form.reset();
                            resetProductForm();
                          }}
                        >
                          Clear
                        </button>
                      </div>
                    </form>
                  </section>
                ) : (
                  <section className="retail-inventory" aria-labelledby="retail-inventory-title">
                    <div className="retail-catalog-toolbar">
                      <div>
                        <h3 id="retail-inventory-title">Product catalog</h3>
                        {!loadingProducts && !productsLoadFailed && (
                          <p>{products.length} {products.length === 1 ? "product" : "products"}</p>
                        )}
                      </div>
                      <button type="button" className="btn-ag" onClick={() => {
                        resetProductForm();
                        setIsProductEditorOpen(true);
                      }}>
                        <Plus size={16} aria-hidden="true" />
                        Add product
                      </button>
                    </div>
                    {loadingProducts ? (
                      <div className="retail-state" role="status">
                        <span className="retail-spinner" aria-hidden="true" />
                        <p>Loading product catalog…</p>
                      </div>
                    ) : productsLoadFailed ? (
                      <div className="retail-state" role="alert">
                        <p>Products could not be loaded.</p>
                        <button type="button" className="btn-outlined" onClick={() => fetchProductsForRetailer(selectedRetailer.retailer_id)}>
                          Try again
                        </button>
                      </div>
                    ) : products.length === 0 ? (
                      <div className="retail-state">
                        <Package size={24} aria-hidden="true" />
                        <p>No products yet.</p>
                      </div>
                    ) : (
                      <ul className="retail-products">
                        {products.map((product) => (
                          <li key={product.product_id} className="retail-product">
                            <div className="retail-product-info">
                              <strong>{product.product_name}</strong>
                              {(product.brand || product.category) && (
                                <p>{[product.brand, product.category].filter(Boolean).join(" · ")}</p>
                              )}
                              <div className="retail-product-numbers">
                                {product.price != null && (
                                  <span><IndianRupee size={13} aria-hidden="true" />{product.price}{product.unit && "/" + product.unit}</span>
                                )}
                                {product.stock_qty != null && <span>Stock {product.stock_qty}</span>}
                              </div>
                            </div>
                            <span className={"retail-tag " + (product.is_active ? "tag-positive" : "tag-neutral")}>
                              {product.is_active ? "Active" : "Inactive"}
                            </span>
                            <div className="retail-product-actions">
                              <button type="button" className="btn-outlined" aria-label={"Edit " + product.product_name} onClick={() => handleEditProduct(product)}>
                                <Edit size={15} aria-hidden="true" />
                                Edit
                              </button>
                              <button type="button" className="btn-outlined" onClick={() => handleToggleProductStatus(product)}>
                                {product.is_active ? "Disable" : "Enable"}
                              </button>
                              <button
                                type="button"
                                className="retail-danger"
                                aria-label={"Remove " + product.product_name}
                                onClick={() => confirmDeleteProduct(product)}
                              >
                                <Trash2 size={15} aria-hidden="true" />
                              </button>
                            </div>
                          </li>
                        ))}
                      </ul>
                    )}
                  </section>
                )}
              </>
            ) : (
              <div className="retail-state retail-catalog-idle">
                <span className="retail-avatar"><Package size={22} aria-hidden="true" /></span>
                <h2 id="retail-catalog-title">Retailer catalog</h2>
                <p>Select a retailer to see its shop details, stock and products.</p>
              </div>
            )}
          </section>
        </div>

        <dialog
          ref={deleteDialogRef}
          className="ag-modal"
          aria-labelledby="retail-delete-title"
          onClose={() => setProductToDelete(null)}
          onCancel={(event) => { if (deletingProduct) event.preventDefault(); }}
        >
          <h3 id="retail-delete-title">Remove product?</h3>
          <p><strong>{productToDelete?.product_name}</strong> will be removed from this retailer’s catalog.</p>
          <div className="ag-form-actions">
            <button type="button" className="btn-outlined" disabled={deletingProduct} onClick={() => deleteDialogRef.current.close()}>
              Cancel
            </button>
            <button type="button" className="retail-danger" disabled={deletingProduct} onClick={handleDeleteProduct}>
              <Trash2 size={16} aria-hidden="true" />
              {deletingProduct ? "Removing…" : "Remove product"}
            </button>
          </div>
        </dialog>
      </div>
    </>
  );
};

export default RetailManager;
