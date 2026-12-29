const jwt = require("jsonwebtoken");
const { asyncLocalStorage, basePool } = require("../db/database");
const { validBinding } = require("../services/credentialBinding");
const SECRET_KEY = process.env.SECRET_KEY;
const uuid = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

async function canAccessAccount(req, res, token) {
  const writesFile = Boolean(process.env.AGRHI_DELETION_SECRET) && req.method === 'POST' && /^\/api\/(?:community\/createPost|profile\/upload-photo|sync\/images\/upload|shop-images\/upload|product-images\/upload(?:-farm)?)\/?(?:\?|$)/i.test(req.originalUrl);
  let client;
  try {
    if (writesFile) {
      client = await basePool.connect();
      await client.query('BEGIN');
    }
    // Legacy rows lack the key before 004. A missing worker secret must never undo a freeze.
    const result = await (client || basePool).query(
      `SELECT password, to_jsonb(u)->>'deletion_started_at' AS deletion_started_at
       FROM users_auth u WHERE user_id=$1 ${client ? 'FOR KEY SHARE' : ''}`,
      [token.user_id],
    );
    const account = result.rows[0];
    if (!account || account.deletion_started_at) {
      res.status(410).json({ success: false, code: 'ACCOUNT_REMOVAL', message: 'Account access has ended' });
      return false;
    }
    if (!validBinding(token, account?.password, SECRET_KEY, "access")) {
      res.status(401).json({ success: false, message: "Invalid or expired account session" });
      return false;
    }
    if (client) {
      const held = client;
      let released = false;
      const release = () => {
        if (released) return;
        released = true;
        held.query('ROLLBACK').then(() => held.release(), () => held.release(true));
      };
      res.once('finish', release);
      res.once('close', release);
      client = null;
    }
    return true;
  } catch {
    res.status(503).json({ success: false, message: 'Account access is temporarily unavailable' });
    return false;
  } finally {
    if (client) {
      try { await client.query('ROLLBACK'); client.release(); }
      catch { client.release(true); }
    }
  }
}

const jwtChecker = (req, res, next) => {
  const authorizationHeader = req.headers["authorization"];

  if (!authorizationHeader) {
    return res.status(401).json({
      message: "Access denied, token missing",
      success: false,
    });
  }

  const token = /^Bearer (\S+)$/i.exec(authorizationHeader)?.[1];

  if (!token) {
    return res.status(401).json({
      message: "Access denied, Invalid token format",
      success: false,
    });
  }

  jwt.verify(token, SECRET_KEY, { algorithms: ["HS256"] }, async (err, decoded) => {
    if (err || !decoded || typeof decoded !== "object") {
      return res
        .status(401)
        .json({
          message: "Access denied, Invalid token or expired",
          success: false,
        });
    }

    if (typeof decoded.user_id !== "string" || !uuid.test(decoded.user_id)) {
      return res.status(401).json({ success: false, message: 'Invalid account session' });
    }
    if (!await canAccessAccount(req, res, decoded)) return;

    req.user_id = decoded.user_id;
    asyncLocalStorage.run({ userId: req.user_id }, () => {
      next();
    });
  });

};

module.exports = jwtChecker;
