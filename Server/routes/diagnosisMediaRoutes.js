const express = require("express");
const fs = require("node:fs/promises");
const path = require("node:path");
const jwtChecker = require("../middleware/jwtChecker");
const { ownsDiagnosisMedia } = require("../services/syncServices");
const logger = require("../utils/logger");

const filenamePattern = /^[a-z0-9_-]{1,128}\.(?:jpg|jpeg|png)$/i;

function diagnosisMediaRoutes(root) {
  const router = express.Router();
  router.use((req, res, next) => {
    res.set({ "Cache-Control": "private, no-store", "X-Content-Type-Options": "nosniff" });
    next();
  });
  router.get("/:filename", jwtChecker, async (req, res) => {
    const filename = req.params.filename;
    if (!filenamePattern.test(filename)) return res.sendStatus(404);

    try {
      if (!await ownsDiagnosisMedia(req.user_id, `/uploads/images/${filename}`)) {
        return res.sendStatus(404);
      }
      const file = path.join(root, filename);
      const info = await fs.lstat(file).catch(() => null);
      if (!info?.isFile() || info.isSymbolicLink()) return res.sendStatus(404);
      return res.sendFile(file, { cacheControl: false, lastModified: false }, error => {
        if (!error) return;
        if (res.headersSent) res.destroy();
        else res.sendStatus(404);
      });
    } catch {
      logger.warn("Private diagnosis media unavailable");
      return res.sendStatus(503);
    }
  });
  return router;
}

module.exports = { diagnosisMediaRoutes, filenamePattern };
