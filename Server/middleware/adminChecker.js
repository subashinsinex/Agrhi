const { basePool } = require("../db/database");
const { isAdministrator } = require("../services/accountRoles");

const adminChecker = async (req, res, next) => {
  try {
    if (!await isAdministrator(basePool, req.user_id)) {
      return res.status(403).json({ message: "Access denied, Admins only" });
    }
    next();
  } catch (error) {
    console.error("Error checking admin status");
    res.status(500).json({ message: "Internal server error" });
  }
};

module.exports = adminChecker;
