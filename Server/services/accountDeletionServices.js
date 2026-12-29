const fs = require('node:fs/promises');
const path = require('node:path');
const crypto = require('node:crypto');
const { basePool } = require('../db/database');

const accountId = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const secretToken = /^[a-f0-9]{64}$/;
const adminCategory = '4bf987aa-5067-4f07-a827-9c685e1fd1c1';
const generic = 'If an eligible account matches, check its registered inbox for a verification code.';
const error = (status, message) => Object.assign(new Error(message), { status });
const cancellationWindow = "interval '168 hours'";
const cancellationDeadline = `created_at + ${cancellationWindow}`;
const requestStateFields = `state,updated_at,failure,
  CASE WHEN state='queued' AND channel IN ('web','app') THEN ${cancellationDeadline} END AS cancel_until,
  (state='queued' AND (channel='admin' OR clock_timestamp()<${cancellationDeadline})) AS can_cancel`;

function configuration() {
  const value = process.env.AGRHI_DELETION_SECRET;
  if (!value || !secretToken.test(value)) throw error(503, 'Account deletion is temporarily unavailable');
  return Buffer.from(value, 'hex');
}

function digest(kind, value) {
  return crypto.createHmac('sha256', configuration()).update(JSON.stringify([kind, value])).digest('hex');
}

function receiptForConfirmation(confirmation) {
  return digest('receipt-secret', confirmation);
}

function seal(address) {
  if (!address) return null;
  const iv = crypto.randomBytes(12);
  const key = Buffer.from(digest('key', 'contact'), 'hex');
  const cipher = crypto.createCipheriv('aes-256-gcm', key, iv);
  const ciphertext = Buffer.concat([cipher.update(address, 'utf8'), cipher.final()]);
  return Buffer.concat([iv, cipher.getAuthTag(), ciphertext]).toString('base64url');
}

function unseal(value) {
  const buffer = Buffer.from(value, 'base64url');
  const key = Buffer.from(digest('key', 'contact'), 'hex');
  const decipher = crypto.createDecipheriv('aes-256-gcm', key, buffer.subarray(0, 12));
  decipher.setAuthTag(buffer.subarray(12, 28));
  return Buffer.concat([decipher.update(buffer.subarray(28)), decipher.final()]).toString('utf8');
}

async function transaction(run, pool = basePool) {
  const client = await pool.connect();
  let discard = false;
  try {
    await client.query('BEGIN');
    const result = await run(client);
    await client.query('COMMIT');
    return result;
  } catch (failure) {
    await client.query('ROLLBACK').catch(() => { discard = true; });
    throw failure;
  } finally {
    client.release(discard);
  }
}

function normalizeAddress(email) {
  return typeof email === 'string' ? email.trim().toLowerCase() : '';
}

async function findAccount(client, purpose, identity) {
  const byApp = purpose === 'app';
  if (byApp && !accountId.test(identity || '')) return null;
  if (!byApp && (identity.length > 254 || !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(identity))) return null;
  const result = await client.query(
    `SELECT user_id,email FROM users_auth WHERE deletion_started_at IS NULL AND email_verified=true
     AND ${byApp ? 'user_id=$1' : 'lower(email)=$1'} LIMIT 2`,
    [identity],
  );
  // Multiple legacy accounts at one normalized address require support verification.
  return result.rows.length === 1 ? result.rows[0] : null;
}

async function allowAttempt(client, key, limit) {
  const { rows } = await client.query(
    `INSERT INTO account_deletion_rates(bucket,expires_at,hits) VALUES ($1,now()+interval '1 hour',1)
     ON CONFLICT (bucket) DO UPDATE SET
       hits=CASE WHEN account_deletion_rates.expires_at<=now() THEN 1 ELSE least(account_deletion_rates.hits+1,10000) END,
       expires_at=CASE WHEN account_deletion_rates.expires_at<=now() THEN EXCLUDED.expires_at ELSE account_deletion_rates.expires_at END
     RETURNING hits`,
    [key],
  );
  return rows[0].hits <= limit;
}

function binding(purpose, value) {
  return digest(purpose === 'app' ? 'app-session' : 'web-email', value);
}

async function start({ purpose, userId, email, session, ip, deliver }) {
  await requireWorker();
  const identity = purpose === 'app' ? userId : normalizeAddress(email);
  const result = await transaction(async client => {
    // Limit the trusted peer before allocating per-identifier state.
    if (!await allowAttempt(client, digest('send-peer', ip || 'unknown'), 25)) return null;
    if (!await allowAttempt(client, digest('send-identifier', identity), 5)) return null;
    await client.query('SELECT pg_advisory_xact_lock(hashtext($1))', [digest('start-lock', identity)]);
    const user = await findAccount(client, purpose, identity);
    if (!user?.email) return null;
    const code = crypto.randomInt(0, 1_000_000).toString().padStart(6, '0');
    const inserted = await client.query(
      `INSERT INTO account_deletion_challenges(user_id,purpose,email_digest,binding_digest,code_digest,expires_at)
       VALUES($1,$2,$3,$4,$5,now()+interval '10 minutes')
       ON CONFLICT(user_id) DO UPDATE SET purpose=EXCLUDED.purpose,email_digest=EXCLUDED.email_digest,
         binding_digest=EXCLUDED.binding_digest,code_digest=EXCLUDED.code_digest,grant_digest=NULL,
         expires_at=EXCLUDED.expires_at,sent_at=now(),attempts=0
       WHERE account_deletion_challenges.sent_at <= now()-interval '60 seconds'`,
      [user.user_id, purpose, digest('email', user.email), binding(purpose, session || identity), digest('code', [user.user_id, code])],
    );
    return inserted.rowCount ? { address: user.email, code } : null;
  });
  if (result) {
    if (purpose === 'app') await deliver(result.address, result.code);
    else void Promise.resolve().then(() => deliver(result.address, result.code)).catch(() => {});
  }
  if (purpose === 'app' && !result) throw error(400, 'A code could not be sent. Verify your email or try again later.');
  return { success: true, message: generic, expiresIn: 600, cooldownSeconds: 60, attemptsRemaining: 5 };
}

async function verify({ purpose, userId, email, session, otp, ip }) {
  const identity = purpose === 'app' ? userId : normalizeAddress(email);
  const result = await transaction(async client => {
    if (!await allowAttempt(client, digest('verify-peer', ip || 'unknown'), 60)) return null;
    if (!await allowAttempt(client, digest('verify-identifier', identity), 12)) return null;
    if (typeof otp !== 'string' || !/^\d{6}$/.test(otp)) return null;
    const user = await findAccount(client, purpose, identity);
    if (!user) return null;
    const { rows } = await client.query(
      `SELECT * FROM account_deletion_challenges WHERE user_id=$1 AND purpose=$2 AND expires_at>now()
       AND attempts<5 AND grant_digest IS NULL AND binding_digest=$3 AND email_digest=$4 FOR UPDATE`,
      [user.user_id, purpose, binding(purpose, session || identity), digest('email', user.email)],
    );
    if (!rows.length) return null;
    const expected = Buffer.from(rows[0].code_digest, 'hex');
    const actual = Buffer.from(digest('code', [user.user_id, otp]), 'hex');
    if (!crypto.timingSafeEqual(expected, actual)) {
      await client.query('UPDATE account_deletion_challenges SET attempts=attempts+1 WHERE user_id=$1', [user.user_id]);
      return null;
    }
    const grant = crypto.randomBytes(32).toString('hex');
    await client.query(
      "UPDATE account_deletion_challenges SET grant_digest=$2,expires_at=now()+interval '10 minutes' WHERE user_id=$1",
      [user.user_id, digest('grant', grant)],
    );
    return { success: true, verificationToken: grant };
  });
  if (!result) throw error(400, 'Invalid or expired verification code');
  return result;
}

function workerConfigured() {
  return process.env.AGRHI_DELETION_WORKER === 'enabled' &&
    process.env.AGRHI_DELETION_INVENTORY === 'verified' &&
    secretToken.test(process.env.AGRHI_DELETION_SECRET || '') &&
    path.isAbsolute(process.env.AGRHI_DELETION_UPLOAD_ROOT || '');
}

// Only the storage mounted by this server can prove that a missing file was removed.
async function verifyStorage(root) {
  try {
    if (!path.isAbsolute(root)) throw new Error();
    const info = await fs.lstat(root);
    if (!info.isDirectory() || info.isSymbolicLink()) throw new Error();
    const actual = await fs.realpath(root);
    const served = await fs.realpath(path.join(__dirname, '..', 'uploads'));
    if (path.relative(actual, served) !== '') throw new Error();
    await fs.access(actual, fs.constants.R_OK | fs.constants.X_OK);
  } catch {
    throw Object.assign(error(503, 'Account deletion storage is unavailable'), { code: 'unverified_storage' });
  }
}

async function requireWorker() {
  if (!workerConfigured()) throw error(503, 'Account deletion processing is temporarily unavailable');
  await verifyStorage(process.env.AGRHI_DELETION_UPLOAD_ROOT);
}

function publicState(row) {
  return {
    success: true, state: row.state, canCancel: row.can_cancel,
    cancelUntil: row.cancel_until,
    updatedAt: row.updated_at,
    needsAttention: Boolean(row.failure),
  };
}

async function queue(client, { user, channel, actor, receipt, confirmation }) {
  const result = await client.query(
    `INSERT INTO account_deletion_requests
       (id,user_id,initiated_by,channel,receipt_digest,confirmation_digest,contact_sealed,created_at,next_attempt_at,request_notice_at)
     VALUES($1,$2,$3,$4,$5,$6,$7,statement_timestamp(),
       statement_timestamp()+CASE WHEN $4 IN ('web','app') THEN ${cancellationWindow} ELSE interval '0' END,
       CASE WHEN $4 IN ('web','app') THEN statement_timestamp() END)
     ON CONFLICT (user_id) WHERE state IN ('queued','processing','cleanup') DO NOTHING
     RETURNING ${requestStateFields}`,
    [crypto.randomUUID(), user.user_id, actor || null, channel, digest('receipt', receipt), confirmation, seal(user.email)],
  );
  if (!result.rowCount) throw error(409, 'A deletion request is already active. Use its original receipt.');
  return { receipt, ...publicState(result.rows[0]) };
}

async function confirm({ purpose, userId, session, grant, accepted }) {
  await requireWorker();
  if (accepted !== true || typeof grant !== 'string' || !secretToken.test(grant)) {
    throw error(400, 'A valid verification and final confirmation are required');
  }
  const confirmation = digest('confirmation', [purpose, grant, session || '']);
  const receipt = receiptForConfirmation(confirmation);
  return transaction(async client => {
    await client.query('SELECT pg_advisory_xact_lock(hashtext($1))', [confirmation]);
    const prior = await client.query(
      `SELECT ${requestStateFields} FROM account_deletion_requests WHERE confirmation_digest=$1 AND created_at>now()-interval '30 days'`,
      [confirmation],
    );
    if (prior.rowCount) return { receipt, ...publicState(prior.rows[0]) };
    const result = await client.query(
      `SELECT c.*,u.email,u.email_verified,u.deletion_started_at FROM account_deletion_challenges c
       JOIN users_auth u USING(user_id) WHERE c.grant_digest=$1 AND c.purpose=$2 AND c.expires_at>now() FOR UPDATE OF c`,
      [digest('grant', grant), purpose],
    );
    const user = result.rows[0];
    if (!user || !user.email_verified || user.deletion_started_at || user.email_digest !== digest('email', user.email) ||
        (purpose === 'app' && (user.user_id !== userId || user.binding_digest !== binding('app', session)))) {
      throw error(400, 'Invalid or expired verification');
    }
    // Recheck under a write-conflicting account row lock before queueing.
    const locked = await client.query(
      'SELECT email,email_verified FROM users_auth WHERE user_id=$1 AND deletion_started_at IS NULL FOR NO KEY UPDATE',
      [user.user_id],
    );
    if (!locked.rows[0]?.email_verified || locked.rows[0].email !== user.email) throw error(400, 'Invalid or expired verification');
    const request = await queue(client, { user, channel: purpose, receipt, confirmation });
    await client.query('DELETE FROM account_deletion_challenges WHERE user_id=$1', [user.user_id]);
    return request;
  });
}

async function administratorRequest(actor, target) {
  await requireWorker();
  if (!accountId.test(target) || actor.toLowerCase() === target.toLowerCase()) throw error(400, 'Select another account');
  return transaction(async client => {
    const authorization = await client.query('SELECT category_id FROM user_details WHERE user_id=$1', [actor]);
    if (authorization.rows[0]?.category_id !== adminCategory) throw error(403, 'Administrator access required');
    const result = await client.query(
      'SELECT user_id,CASE WHEN email_verified THEN email END AS email FROM users_auth WHERE user_id=$1 AND deletion_started_at IS NULL FOR NO KEY UPDATE',
      [target],
    );
    if (!result.rowCount) throw error(404, 'Account unavailable');
    const receipt = crypto.randomBytes(32).toString('hex');
    return queue(client, { user: result.rows[0], channel: 'admin', actor, receipt, confirmation: digest('admin', receipt) });
  });
}

async function receiptOperation(receipt, cancel = false) {
  if (typeof receipt !== 'string' || !secretToken.test(receipt)) throw error(404, 'Request unavailable');
  return transaction(async client => {
    const result = await client.query(
      `SELECT id,${requestStateFields} FROM account_deletion_requests WHERE receipt_digest=$1
       AND (state IN ('queued','processing','cleanup') OR updated_at>now()-interval '30 days') FOR UPDATE`,
      [digest('receipt', receipt)],
    );
    const row = result.rows[0];
    if (!row) throw error(404, 'Request unavailable');
    if (!cancel || row.state === 'canceled') return publicState(row);
    if (row.state !== 'queued') throw error(409, 'Deletion has started and cannot be canceled');
    const updated = await client.query(
      `UPDATE account_deletion_requests
       SET state='canceled',contact_sealed=NULL,request_notice_at=NULL,user_id=NULL,initiated_by=NULL,updated_at=now()
       WHERE id=$1 AND (channel='admin' OR clock_timestamp()<${cancellationDeadline})
       RETURNING ${requestStateFields}`,
      [row.id],
    );
    if (!updated.rowCount) throw error(409, 'The cancellation window has ended');
    return publicState(updated.rows[0]);
  });
}

async function operationalQueue() {
  return transaction(async client => {
    const result = await client.query(
      `SELECT id,channel,state,attempts,failure,updated_at FROM account_deletion_requests
       WHERE state IN ('queued','processing','cleanup') OR failure IS NOT NULL
       ORDER BY updated_at DESC LIMIT 100`,
    );
    return { success: true, items: result.rows };
  });
}

async function retry(id, actor) {
  if (!accountId.test(id || '')) throw error(404, 'Request unavailable');
  return transaction(async client => {
    const result = await client.query(
      `UPDATE account_deletion_requests SET next_attempt_at=now(),last_retry_actor=$2
       WHERE id=$1 AND failure IS NOT NULL
       AND (state IN ('queued','processing','cleanup') OR (state='completed' AND contact_sealed IS NOT NULL))
       RETURNING ${requestStateFields}`, [id,actor],
    );
    if (!result.rowCount) throw error(404, 'Request unavailable for retry');
    return publicState(result.rows[0]);
  });
}

module.exports = {
  administratorRequest, cancellationDeadline, confirm, error, operationalQueue, receiptForConfirmation, receiptOperation, retry, start,
  transaction, unseal, verify, verifyStorage, workerConfigured,
};
