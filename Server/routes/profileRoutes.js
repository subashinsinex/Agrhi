const express = require("express");
const router = express.Router();
const profileServices = require("../services/profileServices");
const jwtChecker = require("../middleware/jwtChecker");
const { sendError: sendTermsError } = require("../services/termsServices");
const multer = require("multer");
const path = require("path");
const fs = require("fs");
const { randomUUID } = require("node:crypto");
const logger = require("../utils/logger");

// Only publish the JPEG after validation. Neither staging nor .tmp is served.
const stagingDir = path.join(__dirname, "..", "uploads", "profile_staging");
const profileStorage = multer.diskStorage({
  destination: stagingDir,
  filename: (req, _file, cb) => {
    const name = randomUUID() + ".jpg";
    req.stagedPhoto = path.join(stagingDir, name);
    cb(null, name);
  },
});

// Accept JPEG, PNG, WEBP files up to 20MB
const profileUpload = multer({
  storage: profileStorage,
  limits: { fileSize: 20 * 1024 * 1024, files: 1 },
  fileFilter: (req, file, cb) => {
    const allowed = ["image/jpeg", "image/jpg", "image/png", "image/webp"];
    const ok =
      allowed.includes(file.mimetype.toLowerCase()) ||
      /\.(jpg|jpeg|png|webp)$/i.test(file.originalname.toLowerCase());
    cb(null, ok);
  },
}).single("image");

// Upload or replace profile photo
router.post(
  "/upload-photo",
  jwtChecker,
  (req, res, next) => profileUpload(req, res, async error => {
    if (!error) return next();
    // A disk write can fail before Multer registers a completed file.
    if (req.stagedPhoto) {
      await fs.promises.unlink(req.stagedPhoto).catch(err => {
        if (err.code !== "ENOENT") logger.warn("Partial photo cleanup failed");
      });
    }
    const status = error.code === "LIMIT_FILE_SIZE" ? 413 : error instanceof multer.MulterError ? 400 : 500;
    res.status(status).json({ success: false, message: "Profile photo upload failed" });
  }),
  async (req, res) => {
    
    try {
      if (!req.file) {
        return res.status(400).json({
          success: false,
          message:
            "No image file provided or file type not allowed. Supported: JPG, PNG, WEBP",
        });
      }

      const picUrl = await profileServices.replaceProfilePicture(req.user_id, req.file);
      res.json({ success: true, pic_url: picUrl });
    } catch (error) {
      if ([400, 401, 404].includes(error.status)) {
        return res.status(error.status).json({ success: false, message: error.message });
      }
      logger.error("POST /upload-photo - Replacement failed", { code: error.code });
      res.status(500).json({ success: false, message: "Profile photo upload failed" });
    }
  },
);

// Get user details by user_id
router.get("/getUserDetails/:user_id", jwtChecker, async (req, res) => {
  res.set("Cache-Control", "private, no-store");
  if (req.user_id.toLowerCase() !== req.params.user_id.toLowerCase()) {
    return res.status(404).json({ success: false, message: "User not found" });
  }
  try {
    const user = await profileServices.getUserById(req.user_id);
    if (!user) {
      return res
        .status(404)
        .json({ success: false, message: "User not found" });
    }
    res.json(user);
  } catch (error) {
    logger.error("GET /getUserDetails - Error:", {
      user_id: req.params.user_id,
      error,
    });
    res
      .status(500)
      .json({ success: false, message: "Error fetching user details" });
  }
});

// Register new user
router.post("/createUser", async (req, res) => {
  
  try {
    const result = await profileServices.createUser(req.body);
    res
      .status(201)
      .json({
        success: true,
        message: "User registered successfully",
        user: result,
      });
  } catch (error) {
    if (error.isTermsError) return sendTermsError(res, error);
    if (["PROFILE_CATEGORY_INVALID", "PROFILE_PASSWORD_INVALID"].includes(error.code)) {
      return res.status(400).json({ success: false, message: error.message });
    }
    logger.warn("Registration request failed");
    const duplicateErrors = [
      "Phone number already exist",
      "Email already exist",
      "Phone number and email already exist",
    ];
    if (duplicateErrors.includes(error.message)) {
      return res.status(400).json({ success: false, message: error.message });
    }
    res.status(500).json({ success: false, message: "Error creating user" });
  }
});

// Update user profile (own profile only)
router.put("/updateUser/:userid", jwtChecker, async (req, res) => {
  
  try {
    const user_id = req.params.userid;
    if (req.user_id !== user_id) {
      return res
        .status(403)
        .json({
          success: false,
          message: "You can only update your own profile",
        });
    }
    const result = await profileServices.updateUser(user_id, req.body);
    res.json({ success: true, ...result });
  } catch (error) {
    logger.error("PUT /updateUser - Error:", {
      user_id: req.params.userid,
      error,
    });
    res.status(500).json({ success: false, message: "Error updating user" });
  }
});

// Remove profile picture (own profile only)
router.delete(
  "/remove-profile-picture/:user_id",
  jwtChecker,
  async (req, res) => {
    
    try {
      const userId = req.params.user_id;
      if (req.user_id !== userId) {
        return res
          .status(403)
          .json({
            success: false,
            message: "You can only remove your own profile picture",
          });
      }

      await profileServices.replaceProfilePicture(userId, null);
      res.json({ success: true, message: "Profile picture removed" });
    } catch (error) {
      if (error.status === 404) {
        return res.status(404).json({ success: false, message: error.message });
      }
      logger.error("DELETE /remove-profile-picture - Error:", {
        userId: req.params.user_id,
        error,
      });
      res.status(500).json({ success: false, message: "Profile picture removal failed" });
    }
  },
);

module.exports = router;
