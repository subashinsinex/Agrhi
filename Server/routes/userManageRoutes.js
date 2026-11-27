const express = require("express");
const router = express.Router();
const userManageServices = require("../services/userManageServices");
const jwtChecker = require("../middleware/jwtChecker");
const adminChecker = require("../middleware/adminChecker");
const logger = require("../utils/logger");
const deletion = require("../services/accountDeletionServices");
const deletionRoutes = require("./accountDeletionRoutes");

router.post('/delete-account-request', deletionRoutes.initiatePublic);

// Get all users (admin only)
router.get("/getUser", jwtChecker, adminChecker, async (req, res) => {
  res.set("Cache-Control", "private, no-store");
  try {
    const users = await userManageServices.getUsers();
    res.json(users);
  } catch (error) {
    logger.error("GET /getUser - Error:", error);
    res.status(500).json({ message: "Error fetching users" });
  }
});

// Create new user
router.post("/postUser", jwtChecker, adminChecker, async (req, res) => {
  
  try {
    const result = await userManageServices.postUser(req.user_id, req.body);
    res.status(201).json(result);
  } catch (error) {
    if (error.status === 403) return res.status(403).json({ message: error.message });
    logger.error("POST /postUser - Error:", error);
    res.status(500).json({ message: "Error creating user" });
  }
});

// Update user
router.put("/putUser/:userid", jwtChecker, adminChecker, async (req, res) => {
  
  try {
    const result = await userManageServices.putUser(
      req.user_id,
      req.params.userid,
      req.body,
    );
    res.json(result);
  } catch (error) {
    if ([403, 404].includes(error.status)) return res.status(error.status).json({ message: error.message });
    logger.error("PUT /putUser - Error:", {
      user_id: req.params.userid,
      error,
    });
    res.status(500).json({ message: "Error updating user" });
  }
});

// Delete user (admin only)
router.delete(
  "/deleteUser/:userid",
  jwtChecker,
  adminChecker,
  deletionRoutes.respond(req => deletion.administratorRequest(req.user_id, req.params.userid), 202),
);

// Get reference table versions
router.get("/rtv", jwtChecker, async (req, res) => {
  
  try {
    const versions = await userManageServices.getReferenceTableVersions();
    res.json(versions);
  } catch (error) {
    logger.error("GET /rtv - Error:", error);
    res
      .status(500)
      .json({ message: "Error fetching reference table versions" });
  }
});

module.exports = router;
