const express = require("express");
const router = express.Router();
const multer = require("multer");
const path = require("path");
const fs = require("fs");
const { randomUUID } = require("node:crypto");
const { filenamePattern } = require("./diagnosisMediaRoutes");
const jwtChecker = require("../middleware/jwtChecker");
const syncServices = require("../services/syncServices");
const db = require("../db/database");
const logger = require("../utils/logger");

// Setup uploads directory
const uploadsDir = path.join(__dirname, "../uploads/images");
fs.mkdirSync(uploadsDir, { recursive: true });

const upload = multer({
  storage: multer.diskStorage({
    destination: uploadsDir,
    filename: (req, file, cb) => cb(null, randomUUID() + ".incoming"),
  }),
  limits: { fileSize: 10 * 1024 * 1024, files: 1, fields: 2, parts: 3 },
});
const uuid = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

async function imageExtension(file) {
  const handle = await fs.promises.open(file, "r");
  try {
    const prefix = Buffer.alloc(8);
    const { bytesRead } = await handle.read(prefix, 0, prefix.length, 0);
    if (bytesRead === 8 && prefix.equals(Buffer.from("89504e470d0a1a0a", "hex"))) return ".png";
    if (bytesRead >= 3 && prefix[0] === 255 && prefix[1] === 216 && prefix[2] === 255) return ".jpg";
    return null;
  } finally {
    await handle.close();
  }
}

// Batch upload analyses metadata
router.post("/batch-upload", jwtChecker, async (req, res) => {
  
  try {
    if (!req.user_id) {
      return res
        .status(401)
        .json({ error: "Authentication failed", success: false });
    }

    const { analyses } = req.body;

    if (!Array.isArray(analyses) || analyses.length === 0 ||
        analyses.some(analysis => !analysis || typeof analysis !== "object" || Array.isArray(analysis))) {
      return res
        .status(400)
        .json({ error: "Provide a nonempty list of analyses", success: false });
    }

    if (analyses.some((a) => a.user_id !== req.user_id)) {
      return res
        .status(403)
        .json({ error: "User ID mismatch in analyses", success: false });
    }

    const result = await syncServices.batchUploadAnalyses(
      req.user_id,
      analyses,
    );
    res.status(200).json(result);
  } catch (error) {
    if ([400, 404].includes(error.status)) return res.status(error.status).json({ success: false, message: error.message });
    logger.warn("Diagnosis metadata sync failed");
    res
      .status(500)
      .json({
        error: "Internal server error",
        success: false,
        message: "Sync failed",
      });
  }
});

// Download analysis changes (incremental sync)
router.get("/changes", jwtChecker, async (req, res) => {
  
  try {
    if (!req.user_id) {
      return res
        .status(401)
        .json({ error: "Authentication failed", success: false });
    }

    const result = await syncServices.getAnalysisChanges(
      req.user_id,
      req.query.since,
    );
    res.status(200).json(result);
  } catch (error) {
    logger.error("GET /changes - Error:", error);
    res
      .status(500)
      .json({ error: "Internal server error", message: error.message });
  }
});

router.post("/images/upload", jwtChecker, (req, res, next) => {
  upload.single("image")(req, res, error => {
    if (error) return res.status(400).json({ success: false, message: "Invalid diagnosis image upload" });
    next();
  });
}, async (req, res) => {
  let staged = req.file?.path;
  try {
    const { image_id } = req.body;
    if (typeof image_id !== "string" || !uuid.test(image_id) || !staged) {
      return res.status(400).json({ success: false, message: "An analysis image and valid image ID are required" });
    }
    const extension = await imageExtension(staged);
    if (!extension) return res.status(400).json({ success: false, message: "Use a JPG or PNG image" });

    const filename = randomUUID() + extension;
    const target = path.join(uploadsDir, filename);
    await fs.promises.rename(staged, target);
    staged = target;
    const proposedUrl = "/uploads/images/" + filename;
    const savedUrl = await syncServices.saveImageMetadata(image_id, proposedUrl, req.user_id);
    if (savedUrl === proposedUrl) staged = null;
    const savedFile = path.basename(savedUrl);
    if (savedUrl !== "/uploads/images/" + savedFile || !filenamePattern.test(savedFile)) {
      return res.status(404).json({ success: false, message: "Analysis image unavailable" });
    }

    res.status(200).json({
      success: true, server_image_url: savedUrl, image_id, filename: savedFile, size: req.file.size,
    });
  } catch (error) {
    if (error.status === 404) return res.status(404).json({ success: false, message: "Analysis image unavailable" });
    logger.warn("Diagnosis image upload failed");
    res.status(500).json({ success: false, message: "Diagnosis image upload failed" });
  } finally {
    if (staged) await fs.promises.unlink(staged).catch(() => logger.warn("Diagnosis temporary image cleanup failed"));
  }
});

// Get sync status and analysis/image counts
router.get("/sync/status", jwtChecker, async (req, res) => {
  
  try {
    if (!req.user_id) {
      return res
        .status(401)
        .json({ error: "Authentication failed", success: false });
    }

    const userId = req.user_id;

    const [analysisCount, imageCount] = await Promise.all([
      db.query(
        "SELECT COUNT(*) as count FROM disease_analysis_results WHERE user_id = $1",
        [userId],
      ),
      db.query(
        "SELECT COUNT(*) as count FROM images WHERE image_id IN (SELECT image_id FROM disease_analysis_results WHERE user_id = $1)",
        [userId],
      ),
    ]);

    res.status(200).json({
      success: true,
      user_id: userId,
      total_analyses: parseInt(analysisCount.rows[0].count),
      total_images: parseInt(imageCount.rows[0].count),
      server_time: new Date().toISOString(),
    });
  } catch (error) {
    logger.error("GET /sync/status - Error:", error);
    res
      .status(500)
      .json({ error: "Internal server error", message: error.message });
  }
});

module.exports = router;
