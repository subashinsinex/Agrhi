const express = require("express");
const router = express.Router();
const loginServices = require("../services/loginServices");
const logger = require("../utils/logger");
const { createRateLimit } = require("../utils/rateLimit");

const loginAttempts = createRateLimit({ limit: 10, windowMs: 15 * 60 * 1000 });

// Login with phone number and password
router.post("/login", async (req, res) => {
  
  try {
    const { phone_number, password, platform } = req.body || {};
    const phone = String(phone_number ?? "").trim();
    if (!/^\+?\d{1,20}$/.test(phone) || typeof password !== "string") {
      return res.status(401).json({ message: "Invalid phone number or password" });
    }

    // Count before checking the password so parallel guesses are limited too.
    // Numeric columns ignore a plus sign and leading zeros, so the key does too.
    const attemptKey = phone.replace(/^\+?0*/, "");
    const retryAfter = loginAttempts.take(attemptKey);
    if (retryAfter) {
      res.set("Retry-After", String(retryAfter));
      return res.status(429).json({
        message: "Too many sign-in attempts. Try again in 15 minutes.",
      });
    }
    const result = await loginServices.login(phone, password, platform);

    if (result.success) {
      loginAttempts.clear(attemptKey);
      return res.status(200).json({
        access_token: result.access_token,
        refresh_token: result.refresh_token,
        message: "Login successful",
      });
    }

    return res.status(401).json({ message: result.message });
  } catch (error) {
    logger.error("POST /login - Error:", error);
    res.status(500).json({ message: "Internal server error" });
  }
});

// Refresh access token using refresh token
router.post("/refreshtoken", (req, res) => {
  
  loginServices.refreshToken(req, res);
});

module.exports = router;
