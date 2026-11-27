const express = require("express");
const router = express.Router();
const multer = require("multer");
const path = require("path");
const fs = require("fs");
const jwtChecker = require("../middleware/jwtChecker");
const { requireTerms } = require("../services/termsServices");
const productImageService = require("../services/productImageServices");
const logger = require("../utils/logger");
const { randomUUID } = require("node:crypto");

// Setup product images upload directory
const uploadsDir = path.join(__dirname, "..", "uploads", "product_image");
if (!fs.existsSync(uploadsDir)) {
  fs.mkdirSync(uploadsDir, { recursive: true });
  logger.server(`Created product images directory: ${uploadsDir}`);
}

// Keep uploads outside all public media mounts until they are validated.
const stagingDir = path.join(__dirname, "..", "uploads", "listing_staging");
fs.mkdirSync(stagingDir, { recursive: true });

const storage = multer.diskStorage({
  destination: (req, file, cb) => cb(null, stagingDir),
  filename: (req, file, cb) => {
    cb(null, randomUUID() + ".jpg");
  },
});

// Accept only JPEG and PNG files up to 10MB
const upload = multer({
  storage,
  limits: { fileSize: 10 * 1024 * 1024, files: 1, fields: 2, parts: 3 },
  fileFilter: (req, file, cb) => {
    const allowed = ["image/jpeg", "image/jpg", "image/png"];
    const ok =
      allowed.includes(file.mimetype.toLowerCase()) ||
      /\.(jpg|jpeg|png)$/i.test(file.originalname.toLowerCase());
    cb(null, ok);
  },
});

const uuidRegex =
  /^[0-9a-f]{8}-[0-9a-f]{4}-[1-5][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;

// Shared validator for product_id and file presence
function validateUpload(product_id, file, res) {
  if (!product_id || product_id === "" || product_id === "undefined") {
    res
      .status(400)
      .json({ success: false, error: "Valid product_id (UUID) is required" });
    return false;
  }
  if (!uuidRegex.test(product_id)) {
    res
      .status(400)
      .json({
        success: false,
        error: "Invalid product_id format (must be UUID)",
      });
    return false;
  }
  if (!file) {
    res.status(400).json({ success: false, error: "No image file provided" });
    return false;
  }
  return true;
}

router.use(jwtChecker);

// Upload image for retail product
router.post("/upload", requireTerms, upload.single("image"), async (req, res) => {
  
  try {
    if (!req.user_id) {
      return res
        .status(401)
        .json({ success: false, error: "Authentication failed" });
    }

    const { product_id } = req.body;
    if (!validateUpload(product_id, req.file, res)) {
      if (req.file) await fs.promises.unlink(req.file.path).catch(() => {});
      return;
    }

    const result = await productImageService.saveProductImage(
      req.file,
      product_id,
      req.user_id,
    );

    return res.status(200).json({
      success: true,
      image_id: result.image_id,
      image_url: result.image_url,
      product: result.product,
    });
  } catch (error) {
    if ([400, 404].includes(error.status)) {
      return res.status(error.status).json({ success: false, error: error.message });
    }
    logger.warn("Listing image replacement failed");
    return res.status(500).json({ success: false, error: "Image replacement failed" });
  }
});

// Upload image for farm product
router.post("/upload-farm", requireTerms, upload.single("image"), async (req, res) => {
  
  try {
    if (!req.user_id) {
      return res
        .status(401)
        .json({ success: false, error: "Authentication failed" });
    }

    const { product_id } = req.body;
    if (!validateUpload(product_id, req.file, res)) {
      if (req.file) await fs.promises.unlink(req.file.path).catch(() => {});
      return;
    }

    const result = await productImageService.saveFarmProductImage(
      req.file,
      product_id,
      req.user_id,
    );

    return res.status(200).json({
      success: true,
      image_id: result.image_id,
      image_url: result.image_url,
      product: result.product,
    });
  } catch (error) {
    if ([400, 404].includes(error.status)) {
      return res.status(error.status).json({ success: false, error: error.message });
    }
    logger.warn("Listing image replacement failed");
    return res.status(500).json({ success: false, error: "Image replacement failed" });
  }
});

module.exports = router;
