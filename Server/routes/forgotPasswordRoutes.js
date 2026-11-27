const router = require("express").Router();
const service = require("../services/forgotPasswordService");
const logger = require("../utils/logger");
const passwordPolicy = require("../services/passwordPolicy");

const limits = new Map();
const WINDOW_MS = 15 * 60 * 1000;
let nextSweep = 0;
router.use((req, res, next) => {
  res.set("Cache-Control", "private, no-store");
  const now = Date.now();
  if (now >= nextSweep) {
    for (const [key, bucket] of limits) {
      if (bucket.expires <= now) limits.delete(key);
    }
    nextSweep = now + 60_000;
  }
  // Express trusts forwarded headers globally. Use the transport peer here
  // until a deployment-specific trusted proxy policy is verified.
  const key = req.socket.remoteAddress || "unknown";
  let bucket = limits.get(key);
  if (!bucket || bucket.expires <= now) {
    if (!bucket && limits.size >= 4096) {
      return res.status(429).json({ success: false, message: "Try again later" });
    }
    bucket = { expires: now + WINDOW_MS, count: 0 };
    limits.set(key, bucket);
  }
  if (++bucket.count > 30) {
    res.set("Retry-After", String(Math.ceil((bucket.expires - now) / 1000)));
    return res.status(429).json({ success: false, message: "Try again later" });
  }
  next();
});

const validMobile = value => (typeof value === "string" || typeof value === "number") &&
  /^\d{10}$/.test(String(value));

function respond(fn) {
  return async (req, res) => {
    try {
      await fn(req, res);
    } catch {
      logger.warn("Password recovery request failed");
      res.status(503).json({ success: false, message: "Try again later" });
    }
  };
}

router.post("/request", respond(async (req, res) => {
  const { mobile } = req.body || {};
  if (!validMobile(mobile)) return res.status(400).json({ success: false, message: "Enter a 10-digit mobile number" });
  const start = Date.now();
  const result = await service.requestPasswordReset({
    mobile: String(mobile),
    ipAddress: req.socket.remoteAddress,
    userAgent: req.get("user-agent")?.slice(0, 512),
  });
  const remaining = 300 - (Date.now() - start);
  if (remaining > 0) await new Promise(resolve => setTimeout(resolve, remaining));
  res.json(result);
}));

router.post("/verify-token", respond(async (req, res) => {
  const result = await service.verifyResetToken(req.body?.token);
  res.status(result.success ? 200 : 400).json(result);
}));

router.post("/reset", respond(async (req, res) => {
  const { token, newPassword } = req.body || {};
  if (!service.validToken(token)) {
    return res.status(400).json({ success: false, message: "Invalid or expired reset token" });
  }
  if (!passwordPolicy.validNewPassword(newPassword)) {
    return res.status(400).json({
      success: false,
      message: passwordPolicy.message,
    });
  }
  const result = await service.resetPassword({ token, newPassword, ipAddress: req.socket.remoteAddress });
  res.status(result.success ? 200 : 400).json(result);
}));

// Keep the old route contract without returning per-account state.
router.get("/status/:mobile", (req, res) => {
  if (!validMobile(req.params.mobile)) return res.status(400).json({ success: false, message: "Invalid mobile number" });
  res.json({ success: true, canRequest: true, attemptsRemaining: 3 });
});

module.exports = router;
