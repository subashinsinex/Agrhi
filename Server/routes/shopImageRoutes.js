const express = require("express");
const router = express.Router();
const multer = require("multer");
const path = require("path");
const fs = require("fs");
const jwtChecker = require("../middleware/jwtChecker");
const { requireTerms } = require("../services/termsServices");
const shopImageService = require("../services/shopImageServices");
const logger = require("../utils/logger");
const { randomUUID } = require("node:crypto");

// Setup shop images upload directory
const uploadsDir = path.join(__dirname, "..", "uploads", "shop_images");
if (!fs.existsSync(uploadsDir)) {
  fs.mkdirSync(uploadsDir, { recursive: true });
  logger.server(`Created shop images directory: ${uploadsDir}`);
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

// Upload shop image for retailer
router.post("/upload", jwtChecker, requireTerms, upload.single("image"), async (req, res) => {
  
  try {
    if (!req.user_id) {
      return res
        .status(401)
        .json({ success: false, error: "Authentication failed" });
    }

    const { retailer_id } = req.body;

    if (!retailer_id) {
      if (req.file) await fs.promises.unlink(req.file.path).catch(() => {});
      return res
        .status(400)
        .json({ success: false, error: "retailer_id is required" });
    }

    if (!req.file) {
      return res
        .status(400)
        .json({ success: false, error: "No image file provided" });
    }

    const result = await shopImageService.saveShopImageForRetailer(
      req.file,
      retailer_id,
      req.user_id,
    );

    return res.status(200).json({
      success: true,
      image_id: result.image_id,
      image_url: result.image_url,
      retailer: result.retailer,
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
