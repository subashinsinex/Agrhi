const express = require("express");
const router = express.Router();
const subsidiesServices = require("../services/subsidiesServices");
const jwtChecker = require("../middleware/jwtChecker");
const adminChecker = require("../middleware/adminChecker");
const logger = require("../utils/logger");

router.use((_req, res, next) => {
  res.set("Cache-Control", "private, no-store");
  next();
});

function mutationError(res, error, message) {
  if ([400, 404].includes(error.status)) return res.status(error.status).json({ message: error.message });
  if (error.code === "22P02") return res.status(400).json({ message: "Invalid subsidy ID." });
  logger.error(message, error);
  return res.status(500).json({ message });
}

router.get("/getSubsidy", jwtChecker, async (req, res) => {
  
  try {
    const subsidies = await subsidiesServices.getSubsidies();
    res.json(subsidies);
  } catch (error) {
    logger.error("GET /getSubsidy - Error:", error);
    res.status(500).json({ message: "Error fetching subsidies" });
  }
});

router.get("/admin/catalog", jwtChecker, adminChecker, async (_req, res) => {
  try {
    res.json(await subsidiesServices.getAdminSubsidies());
  } catch (error) {
    mutationError(res, error, "Error fetching the subsidy catalogue");
  }
});

// Create new subsidy (admin only)
router.post("/postSubsidy", jwtChecker, adminChecker, async (req, res) => {
  
  try {
    const result = await subsidiesServices.postSubsidy(req.body);
    res.status(201).json(result);
  } catch (error) {
    mutationError(res, error, "Error creating subsidy");
  }
});

// Update existing subsidy (admin only)
router.put(
  "/putSubsidy/:subsidyid",
  jwtChecker,
  adminChecker,
  async (req, res) => {
    
    try {
      const result = await subsidiesServices.putSubsidy(
        req.params.subsidyid,
        req.body,
      );
      res.json(result);
    } catch (error) {
      mutationError(res, error, "Error updating subsidy");
    }
  },
);

// Archive subsidy (admin only)
router.delete(
  "/deleteSubsidy/:subsidyid",
  jwtChecker,
  adminChecker,
  async (req, res) => {
    
    try {
      const result = await subsidiesServices.deleteSubsidy(
        req.params.subsidyid,
      );
      res.json(result);
    } catch (error) {
      mutationError(res, error, "Error archiving subsidy");
    }
  },
);

router.post("/restoreSubsidy/:subsidyid", jwtChecker, adminChecker, async (req, res) => {
  try {
    res.json(await subsidiesServices.restoreSubsidy(req.params.subsidyid));
  } catch (error) {
    mutationError(res, error, "Error restoring subsidy");
  }
});

// Get state names for dropdowns (public)
router.get("/states", async (req, res) => {
  
  try {
    const states = await subsidiesServices.getStateNames();
    res.json(states);
  } catch (error) {
    logger.error("GET /states - Error:", error);
    res.status(500).json({ message: "Error fetching states" });
  }
});

module.exports = router;
