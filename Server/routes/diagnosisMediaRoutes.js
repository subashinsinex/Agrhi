const express = require("express");
const fs = require("node:fs/promises");
const path = require("node:path");
const jwtChecker = require("../middleware/jwtChecker");
const adminChecker = require("../middleware/adminChecker");
const {
  ownsDiagnosisMedia,
  hasActiveDiagnosisReportMedia,
} = require("../services/syncServices");
const logger = require("../utils/logger");

const filenamePattern = /^[a-z0-9_-]{1,128}\.(?:jpg|jpeg|png)$/i;

function diagnosisMediaRoutes(root, { forReports = false } = {}) {
  const router = express.Router();
  const accessChecks = forReports ? [jwtChecker, adminChecker] : [jwtChecker];
  router.use((req, res, next) => {
    res.set({
      "Cache-Control": "private, no-store",
      "X-Content-Type-Options": "nosniff",
    });
    next();
  });
  router.get("/:filename", ...accessChecks, async (req, res) => {
    const filename = req.params.filename;
    if (!filenamePattern.test(filename)) return res.sendStatus(404);

    try {
      const imageUrl = `/uploads/images/${filename}`;
      const allowed = forReports
        ? await hasActiveDiagnosisReportMedia(imageUrl)
        : await ownsDiagnosisMedia(req.user_id, imageUrl);
      if (!allowed) return res.sendStatus(404);
      const file = path.join(root, filename);
      const info = await fs.lstat(file).catch(() => null);
      if (!info?.isFile() || info.isSymbolicLink()) return res.sendStatus(404);
      return res.sendFile(
        file,
        { cacheControl: false, lastModified: false },
        (error) => {
          if (!error) return;
          if (res.headersSent) res.destroy();
          else res.sendStatus(404);
        },
      );
    } catch {
      logger.warn("Private diagnosis media unavailable");
      return res.sendStatus(503);
    }
  });
  return router;
}

module.exports = { diagnosisMediaRoutes, filenamePattern };
