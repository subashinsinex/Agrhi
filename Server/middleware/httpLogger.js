const logger = require("../utils/logger");

module.exports = (req, res, next) => {
  const start = Date.now();
  res.on("finish", () => {
    const route = req.route?.path;
    logger.http({
      method: req.method,
      endpoint: typeof route === "string" ? route : "unmatched",
      status_code: res.statusCode,
      duration_ms: Date.now() - start,
    });
  });
  next();
};
