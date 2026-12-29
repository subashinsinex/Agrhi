const express = require("express");
const router = express.Router();
const {
  getAppConfig,
  updateAppConfig,
  storeUrl,
  validBuild,
  packageName,
} = require("../services/developerServices");
const jwtChecker = require("../middleware/jwtChecker");
const adminChecker = require("../middleware/adminChecker");
const logger = require("../utils/logger");

// Check if app update is needed based on build number
router.post("/config", async (req, res) => {
  
  try {
    const { build_number, platform, package_name } = req.body || {};
    const legacy = platform === undefined && package_name === undefined;
    if (!legacy && ((platform !== "android" && platform !== "ios") || package_name !== packageName)) {
      return res.status(400).json({ error: "Invalid app identity", needs_update: false });
    }
    const target = legacy ? "android" : platform;
    if (!validBuild(build_number) || Number(build_number) === 0) return res.status(400).json({ error: "Invalid build number", needs_update: false });
    const config = await getAppConfig(target);
    const currentBuild = Number(build_number);
    const latestBuild = validBuild(config?.latest_build_number) ? Number(config.latest_build_number) : 0;
    const url = storeUrl(config?.url, target);
    const needsUpdate = Boolean(url) && currentBuild < latestBuild;

    res.json({
      platform: target,
      package_name: packageName,
      needs_update: needsUpdate,
      current_build_number: currentBuild,
      latest_build_number: latestBuild,
      latest_version: config?.latest_version,
      update_message: config?.update_message,
      store_url: url,
    });
  } catch (error) {
    logger.error("POST /config - Error:", error);
    res.status(500).json({ error: "Server error", needs_update: false });
  }
});

// Update app config (version, build number, store URL)
router.put("/updateConfig", jwtChecker, adminChecker, async (req, res) => {
  
  try {
    const updated = await updateAppConfig(req.user_id, req.body);
    res.json(updated);
  } catch (error) {
    if (error.status === 400 || error.status === 403) {
      return res.status(error.status).json({ message: error.message });
    }
    logger.error("Application update configuration change failed");
    res.status(500).json({ message: "Error updating app config" });
  }
});

module.exports = router;
