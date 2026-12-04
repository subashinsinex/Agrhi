const { isIP } = require("node:net");
const logger = require("../utils/logger");

module.exports = (req, res, next) => {
  const start = Date.now();
  res.on("finish", () => {
    const route = req.route?.path;
    const peer = req.socket?.remoteAddress;
    const ipv4 = peer?.startsWith("::ffff:") ? peer.slice(7) : null;
    const ip = ipv4 && isIP(ipv4) === 4 ? ipv4 : peer;
    const hasIp = Boolean(ip && isIP(ip));
    const showIdentifiers = process.env.AGRHI_HTTP_LOG_IDENTIFIERS === "true";
    logger.http({
      method: req.method,
      endpoint: typeof route === "string" ? route : "unmatched",
      authenticated: Boolean(req.user_id),
      hasIp,
      user_id: showIdentifiers ? req.user_id : undefined,
      ip: showIdentifiers && hasIp ? ip : undefined,
      status_code: res.statusCode,
      duration_ms: Date.now() - start,
    });
  });
  next();
};
