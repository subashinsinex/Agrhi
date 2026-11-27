const pool = require("../db/database");
const jwt = require("jsonwebtoken");
const bcrypt = require("bcrypt");
const logger = require("../utils/logger");
const { ADMIN_CATEGORY_ID } = require("./accountRoles");
const { binding, validBinding } = require("./credentialBinding");

const SECRET_KEY = process.env.SECRET_KEY;
const REFRESH_KEY = process.env.REFRESH_KEY;

function issueToken(userId, passwordHash, key, kind, expiresIn) {
  return jwt.sign({ user_id: userId, kind, binding: binding(userId, passwordHash, key, kind) },
    key, { algorithm: "HS256", expiresIn });
}

// Authenticate user and return JWT tokens
async function login(phone_number, password, platform) {
  try {
    // Fetch user by phone number
    const userAuthQuery = await pool.query(
      `SELECT u.user_id, u.password FROM users_auth u WHERE u.phone_number = $1
       ${process.env.AGRHI_DELETION_SECRET ? 'AND u.deletion_started_at IS NULL' : ''}`,
      [phone_number],
    );

    if (userAuthQuery.rows.length === 0) {
      logger.warn("Login rejected");
      return { success: false, message: "Invalid phone number or password" };
    }

    const userAuth = userAuthQuery.rows[0];

    // Validate password
    if (!(await bcrypt.compare(password, userAuth.password))) {
      logger.warn("Login rejected");
      return { success: false, message: "Invalid phone number or password" };
    }

    // Fetch user category for role check
    const userDetailsQuery = await pool.query(
      "SELECT category_id FROM user_details WHERE user_id = $1",
      [userAuth.user_id],
    );

    if (userDetailsQuery.rows.length === 0) {
      logger.error("Login failed - User details not found", {
        user_id: userAuth.user_id,
      });
      return { success: false, message: "User details not found" };
    }

    const category_id = userDetailsQuery.rows[0].category_id;

    // Restrict web login to admin category only
    if (
      platform === "web" &&
      category_id !== ADMIN_CATEGORY_ID
    ) {
      logger.warn("Web login rejected for a non-administrator");
      return {
        success: false,
        message: "Access denied: Admins can only login through web",
      };
    }

    // Generate access and refresh tokens
    const access_token = issueToken(userAuth.user_id, userAuth.password, SECRET_KEY, "access", "60m");
    const refresh_token = issueToken(userAuth.user_id, userAuth.password, REFRESH_KEY, "refresh", "7d");

    logger.info("Login successful", {
      user_id: userAuth.user_id,
      platform,
    });

    return { success: true, access_token, refresh_token };
  } catch (error) {
    logger.warn("Login did not complete");
    return { success: false, message: "Error during login process" };
  }
}

// Issue new access token using valid refresh token
async function refreshToken(req, res) {
  const { refresh_token } = req.body;
  logger.info("Token refresh attempt");

  if (!refresh_token) {
    logger.error("Token refresh - No token provided");
    return res.status(401).json({ error: "No token provided" });
  }

  try {
    // Verify refresh token signature
    const decoded = jwt.verify(refresh_token, REFRESH_KEY, { algorithms: ["HS256"] });
    const user_id = decoded.user_id;

    logger.info("Token refresh - Decoded user", { user_id });

    // Validate user still exists
    const user = await pool.query(
      `SELECT user_id, password FROM users_auth WHERE user_id = $1
       ${process.env.AGRHI_DELETION_SECRET ? 'AND deletion_started_at IS NULL' : ''}`,
      [user_id],
    );

    if (user.rows.length === 0) {
      logger.error("Token refresh - User not found", { user_id });
      if (process.env.AGRHI_DELETION_SECRET) {
        return res.status(410).json({ code: 'ACCOUNT_REMOVAL', message: 'Account access has ended' });
      }
      return res.status(403).json({ error: "Invalid refresh token" });
    }

    if (!validBinding(decoded, user.rows[0].password, REFRESH_KEY, "refresh")) {
      return res.status(401).json({ error: "Invalid refresh token" });
    }
    const access_token = issueToken(user_id, user.rows[0].password, SECRET_KEY, "access", "60m");

    logger.info("Token refresh - New access token issued", { user_id });
    return res.status(200).json({ access_token });
  } catch (error) {
    if (error instanceof jwt.JsonWebTokenError) {
      return res.status(401).json({ error: "Invalid refresh token" });
    }
    logger.error("Token refresh failed");
    return res.status(500).json({ error: "Internal server error" });
  }
}

module.exports = { login, refreshToken };
