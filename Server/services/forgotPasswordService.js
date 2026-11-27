const { createHash, randomBytes } = require("node:crypto");
const bcrypt = require("bcrypt");
const { basePool } = require("../db/database");
const email = require("../utils/emailSender");
const logger = require("../utils/logger");

const generic = {
  success: true,
  message: "If this number is registered, a reset link will be sent to the associated email address.",
};
const invalid = { success: false, message: "Invalid or expired reset token" };
const validToken = (token) => typeof token === "string" && /^[a-f0-9]{64}$/.test(token);
const digest = token => createHash("sha256").update(token).digest("hex");
const activeAccount = () => process.env.AGRHI_DELETION_SECRET ? "AND u.deletion_started_at IS NULL" : "";

async function transaction(work) {
  const client = await basePool.connect();
  let discard = false;
  try {
    await client.query("BEGIN");
    const result = await work(client);
    await client.query("COMMIT");
    return result;
  } catch (error) {
    try { await client.query("ROLLBACK"); }
    catch { discard = true; }
    throw error;
  } finally {
    client.release(discard);
  }
}

async function requestPasswordReset({ mobile, ipAddress, userAgent }) {
  const request = await transaction(async (client) => {
    const { rows: [account] } = await client.query(
      `SELECT u.user_id, u.email, d.name FROM users_auth u
       LEFT JOIN user_details d USING (user_id)
       WHERE u.phone_number=$1 ${activeAccount()} FOR UPDATE OF u`,
      [mobile],
    );
    if (!account?.email) return null;

    const { rows: [{ count }] } = await client.query(
      `SELECT count(*)::int AS count FROM password_reset_tokens
       WHERE user_id=$1 AND created_at > now() - interval '24 hours'`,
      [account.user_id],
    );
    if (count >= 3) return null;
    const token = randomBytes(32).toString("hex");
    await client.query(
      `INSERT INTO password_reset_tokens (user_id, token_hash, expires_at, ip_address, user_agent)
       VALUES ($1, $2, now() + interval '1 hour', $3, $4)`,
      [account.user_id, digest(token), ipAddress, userAgent],
    );
    return { to: account.email, username: account.name || "User", resetToken: token, mobile, ipAddress };
  });
  // Keep mail/provider time and delivery outcome out of the public response.
  if (request) {
    void email.sendPasswordResetEmail(request).catch(() => logger.warn("Reset email could not be delivered"));
  }
  return generic;
}

async function verifyResetToken(token) {
  if (!validToken(token)) return invalid;
  const { rowCount } = await basePool.query(
    `SELECT 1 FROM password_reset_tokens p JOIN users_auth u USING (user_id)
     WHERE p.token_hash=$1 AND p.used=false AND p.expires_at > now() ${activeAccount()}`,
    [digest(token)],
  );
  return rowCount === 1 ? { success: true, message: "Token is valid" } : invalid;
}

async function resetPassword({ token, newPassword, ipAddress }) {
  if (!validToken(token)) return invalid;
  const tokenHash = digest(token);
  // Find the owner first. The transaction locks the account before touching
  // reset rows, matching issuance and account-profile changes.
  const { rows: [request] } = await basePool.query(
    "SELECT user_id FROM password_reset_tokens WHERE token_hash=$1 AND used=false AND expires_at > now()",
    [tokenHash],
  );
  if (!request) return invalid;
  const hash = await bcrypt.hash(newPassword, 10);
  const account = await transaction(async (client) => {
    const { rows: [owner] } = await client.query(
      `SELECT u.user_id, u.email, d.name FROM users_auth u
       LEFT JOIN user_details d USING (user_id) WHERE u.user_id=$1 ${activeAccount()} FOR UPDATE OF u`,
      [request.user_id],
    );
    if (!owner) return null;
    const consumed = await client.query(
      `UPDATE password_reset_tokens SET used=true, used_at=clock_timestamp()
       WHERE token_hash=$1 AND user_id=$2 AND used=false AND expires_at > clock_timestamp()`,
      [tokenHash, owner.user_id],
    );
    if (consumed.rowCount !== 1) return null;
    await client.query("UPDATE users_auth SET password=$1 WHERE user_id=$2", [hash, owner.user_id]);
    await client.query("UPDATE user_details SET updated_at=now() WHERE user_id=$1", [owner.user_id]);
    await invalidateResetTokens(client, owner.user_id);
    return owner;
  });
  if (!account) return invalid;
  logger.info("Password reset completed");
  if (account.email) {
    void email.sendPasswordChangedEmail({
      to: account.email, username: account.name || "User", ipAddress, timestamp: new Date(),
    }).catch(() => logger.warn("Password reset notification could not be delivered"));
  }
  return { success: true, message: "Password reset successfully" };
}

async function invalidateResetTokens(db, userId) {
  await db.query(
    "UPDATE password_reset_tokens SET used=true, used_at=clock_timestamp() WHERE user_id=$1 AND used=false",
    [userId],
  );
}

module.exports = { requestPasswordReset, verifyResetToken, resetPassword, validToken, invalidateResetTokens };
