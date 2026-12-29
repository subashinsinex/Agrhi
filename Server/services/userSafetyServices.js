const { basePool } = require('../db/database');

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;
const ADMIN_CATEGORY = '4bf987aa-5067-4f07-a827-9c685e1fd1c1';
const reasons = new Set(['harassment', 'impersonation', 'spam', 'fraud', 'inappropriate', 'other']);
const actions = new Set(['review', 'dismiss', 'warn', 'restrict', 'restore']);
const sources = {
  community_post: "SELECT user_id FROM community_posts WHERE id=$1 AND content_is_publicly_visible('community_post', id::text)",
  community_comment: "SELECT user_id FROM post_comments WHERE id=$1 AND content_is_publicly_visible('community_comment', id::text) AND content_is_publicly_visible('community_post', post_id::text)",
  farm_product: "SELECT farmer_id AS user_id FROM farmer_products WHERE product_id=$1 AND is_available AND content_is_publicly_visible('farm_product', product_id::text)",
  retail_product: "SELECT r.user_id FROM retailer_products p JOIN retailers r USING (retailer_id) WHERE p.product_id=$1 AND p.is_active AND content_is_publicly_visible('retail_product', p.product_id::text)",
};

function error(status, message) {
  return Object.assign(new Error(message), { status });
}

function id(value) {
  if (typeof value !== 'string' || !UUID.test(value)) throw error(400, 'Invalid account or record ID');
  return value.toLowerCase();
}

function otherAccount(actor, value) {
  const subject = id(value);
  if (actor.toLowerCase() === subject) throw error(400, 'This action requires another account');
  return subject;
}

async function transaction(callback) {
  const client = await basePool.connect();
  let discard = false;
  try {
    await client.query('BEGIN');
    await client.query('SET LOCAL ROLE agrhi_admin');
    const result = await callback(client);
    await client.query('COMMIT');
    return result;
  } catch (failure) {
    await client.query('ROLLBACK').catch(() => { discard = true; });
    throw failure;
  } finally {
    client.release(discard);
  }
}

async function lockAccount(client, actor) {
  await client.query("SELECT pg_advisory_xact_lock(hashtext('agrhi-user-safety'), hashtext($1::uuid::text))", [actor]);
}

async function lockPairs(client, actor, subjects) {
  const keys = [...new Set(subjects.filter(Boolean).map(subject =>
    [actor.toLowerCase(), subject.toLowerCase()].sort().join(':'),
  ))].sort();
  for (const key of keys) {
    await client.query("SELECT pg_advisory_xact_lock(hashtext('agrhi-user-pair'), hashtext($1))", [key]);
  }
}

async function requireCommunityParticipation(client, actor) {
  await lockAccount(client, actor);
  const check = await client.query("SELECT user_safety_restricted($1, 'community') AS restricted", [actor]);
  if (check.rows[0].restricted) throw error(403, 'Community participation is restricted. Contact AGRHI support.');
}

async function requireSource(client, actor, subject, sourceType, sourceId) {
  const own = await client.query('SELECT 1 FROM user_blocks WHERE blocker_id=$1 AND blocked_id=$2', [actor, subject]);
  if (own.rowCount) return;
  const sql = Object.hasOwn(sources, sourceType) ? sources[sourceType] : null;
  const numeric = typeof sourceId === 'string' && /^\d{1,19}$/.test(sourceId)
    && BigInt(sourceId) <= 9223372036854775807n;
  const valid = sourceType?.startsWith?.('community_') ? numeric : typeof sourceId === 'string' && UUID.test(sourceId);
  if (!sql || !valid) throw error(404, 'Account unavailable');
  const source = await client.query(sql, [sourceId]);
  if (source.rows[0]?.user_id !== subject) throw error(404, 'Account unavailable');
}

function block(actor, target, source) {
  const subject = otherAccount(actor, target);
  return transaction(async client => {
    await lockPairs(client, actor, [subject]);
    await requireSource(client, actor, subject, source.source_type, source.source_id);
    await client.query('INSERT INTO user_blocks(blocker_id, blocked_id) VALUES ($1,$2) ON CONFLICT DO NOTHING', [actor, subject]);
  });
}

function unblock(actor, target) {
  const subject = otherAccount(actor, target);
  return transaction(async client => {
    await lockPairs(client, actor, [subject]);
    await client.query('DELETE FROM user_blocks WHERE blocker_id=$1 AND blocked_id=$2', [actor, subject]);
  });
}

function page(cursor, limit) {
  const size = Math.min(100, Math.max(1, Number.parseInt(limit, 10) || 30));
  if (!cursor) return [null, null, size + 1];
  if (typeof cursor !== 'string' || cursor.length > 180) throw error(400, 'Invalid cursor');
  const [time, key, extra] = Buffer.from(cursor, 'base64url').toString().split('|');
  if (extra || !Number.isFinite(Date.parse(time))) throw error(400, 'Invalid cursor');
  return [time, id(key), size + 1];
}

function pageResult(rows, overfetch) {
  const result = rows.slice(0, overfetch - 1);
  const last = result.at(-1);
  return {
    items: result.map(({ cursor_at, ...item }) => item),
    next_cursor: rows.length === overfetch
      ? Buffer.from(last.cursor_at + '|' + last.id).toString('base64url') : null,
  };
}

function listBlocks(actor, { cursor, limit }) {
  const params = page(cursor, limit);
  return transaction(async client => {
    const { rows } = await client.query(
      `SELECT b.blocked_id AS id, d.name AS display_name, b.created_at, b.created_at::text AS cursor_at
       FROM user_blocks b LEFT JOIN user_details d ON d.user_id=b.blocked_id
       WHERE b.blocker_id=$1 AND ($2::timestamptz IS NULL OR (b.created_at,b.blocked_id)<($2,$3::uuid))
       ORDER BY b.created_at DESC,b.blocked_id DESC LIMIT $4`,
      [actor, ...params],
    );
    return pageResult(rows, params[2]);
  });
}

function submitReport(actor, body) {
  const subject = otherAccount(actor, body.content_id);
  if (!reasons.has(body.reason)) throw error(400, 'Invalid report reason');
  if (body.description != null && (typeof body.description !== 'string' || body.description.length > 1000)) {
    throw error(400, 'Description must be 1000 characters or fewer');
  }
  return transaction(async client => {
    await requireSource(client, actor, subject, body.source_type, body.source_id);
    await client.query('INSERT INTO user_moderation_cases(subject_id) VALUES ($1) ON CONFLICT DO NOTHING', [subject]);
    await client.query('SELECT id FROM user_moderation_cases WHERE subject_id=$1 FOR UPDATE', [subject]);
    const result = await client.query(
      `INSERT INTO user_reports(reporter_id,subject_id,reason,description)
       VALUES($1,$2,$3,$4) ON CONFLICT DO NOTHING RETURNING id`,
      [actor, subject, body.reason, body.description?.trim() || null],
    );
    if (!result.rowCount) throw error(409, 'You have already reported this account');
    await client.query("UPDATE user_moderation_cases SET review_state='pending',updated_at=now() WHERE subject_id=$1", [subject]);
    return { report_id: result.rows[0].id };
  });
}

function moderationBlockReason(actor, record) {
  if (record.subject_id === actor) return 'self';
  if (record.category_id === ADMIN_CATEGORY) return 'administrator';
  return null;
}

function listCases({ cursor, limit, status, summary, report_limit: override }, actor) {
  const params = page(cursor, limit);
  if (status && !['pending', 'reviewed', 'dismissed'].includes(status)) throw error(400, 'Invalid review state');
  return transaction(async client => {
    if (summary === 'true') {
      let reportLimit;
      if (override === undefined) {
        const { rows: [settings] } = await client.query(
          "SELECT high_priority_threshold FROM moderation_settings WHERE setting_key='default'",
        );
        reportLimit = settings.high_priority_threshold;
      } else {
        if (typeof override !== 'string' || !/^\d{1,10}$/.test(override) || Number(override) > 2147483647) {
          throw error(400, 'Report cutoff must be a whole number from 0 to 2147483647');
        }
        reportLimit = Number(override);
      }
      const { rows } = await client.query(
        `SELECT c.id, c.subject_id, c.review_state, d.name AS display_name, d.category_id, uc.category,
                c.community_restricted, c.marketplace_restricted,
                c.updated_at, c.updated_at::text AS cursor_at, totals.report_count
         FROM user_moderation_cases c
         CROSS JOIN LATERAL (
           SELECT count(*)::int AS report_count FROM user_reports r WHERE r.subject_id=c.subject_id
         ) totals
         LEFT JOIN user_details d ON d.user_id=c.subject_id
         LEFT JOIN user_category uc ON uc.category_id=d.category_id
         WHERE ($4::text IS NULL OR c.review_state=$4)
           AND ($1::timestamptz IS NULL OR (c.updated_at,c.id)<($1,$2::uuid))
           AND totals.report_count > $5
         ORDER BY c.updated_at DESC,c.id DESC LIMIT $3`,
        [...params, status || null, reportLimit],
      );
      const cases = rows.map(({ category_id, ...record }) => ({
        ...record,
        moderation_block_reason: moderationBlockReason(actor, { ...record, category_id }),
      }));
      return { ...pageResult(cases, params[2]), report_limit: reportLimit };
    }
    const { rows } = await client.query(
      `WITH queue AS (
         SELECT c.*, d.name AS display_name FROM user_moderation_cases c
         LEFT JOIN user_details d ON d.user_id=c.subject_id
         WHERE ($4::text IS NULL OR c.review_state=$4)
           AND ($1::timestamptz IS NULL OR (c.updated_at,c.id)<($1,$2::uuid))
         ORDER BY c.updated_at DESC,c.id DESC LIMIT $3
       )
       SELECT q.*, q.updated_at::text AS cursor_at, details.report_count, details.reports
       FROM queue q CROSS JOIN LATERAL (
         SELECT count(*)::int AS report_count,
           COALESCE(jsonb_agg(jsonb_build_object('id',id,'reason',reason,'description',description,
             'created_at',created_at) ORDER BY created_at DESC,id DESC),'[]'::jsonb) AS reports
         FROM user_reports WHERE subject_id=q.subject_id
       ) details ORDER BY q.updated_at DESC,q.id DESC`,
      [...params, status || null],
    );
    return pageResult(rows, params[2]);
  });
}

function caseReports(caseId, { cursor, limit }) {
  const key = id(caseId);
  const params = page(cursor, limit);
  return transaction(async client => {
    const { rows } = await client.query(
      `SELECT r.id, r.reason, r.description, r.created_at, r.created_at::text AS cursor_at
       FROM user_reports r JOIN user_moderation_cases c ON r.subject_id=c.subject_id
       WHERE c.id=$1 AND ($2::timestamptz IS NULL OR (r.created_at,r.id)<($2,$3::uuid))
       ORDER BY r.created_at DESC,r.id DESC LIMIT $4`,
      [key, ...params],
    );
    return pageResult(rows, params[2]);
  });
}

function state(row) {
  const { review_state, community_restricted, marketplace_restricted } = row;
  return { review_state, community_restricted, marketplace_restricted };
}

function action(actor, caseId, body) {
  const key = id(caseId);
  const actionId = id(body.request_id);
  const reason = typeof body.reason === 'string' && body.reason.trim();
  if (!actions.has(body.action) || !reason || reason.length > 1000) throw error(400, 'A valid action and reason are required');
  const changesRestriction = ['restrict', 'restore'].includes(body.action);
  if (changesRestriction && !['community', 'marketplace'].includes(body.scope)) throw error(400, 'Select a restriction scope');
  const message = typeof body.member_message === 'string' && body.member_message.trim();
  if ((body.action === 'warn' && !message) || message.length > 1000) throw error(400, 'Enter a private warning of up to 1000 characters');
  return transaction(async client => {
    const target = (await client.query('SELECT subject_id FROM user_moderation_cases WHERE id=$1', [key])).rows[0];
    if (!target) throw error(404, 'Account case unavailable');
    await lockAccount(client, target.subject_id);
    const record = (await client.query(
      `SELECT c.*, d.category_id FROM user_moderation_cases c
       LEFT JOIN user_details d ON d.user_id=c.subject_id WHERE c.id=$1 FOR UPDATE OF c`, [key],
    )).rows[0];
    if (!record) throw error(404, 'Account case unavailable');
    const blocked = moderationBlockReason(actor, record);
    if (blocked) {
      throw error(403, blocked === 'self'
        ? 'You cannot moderate your own account.'
        : 'Moderation actions are unavailable for administrator accounts.');
    }
    const prior = (await client.query('SELECT case_id, admin_id FROM user_moderation_actions WHERE id=$1', [actionId])).rows[0];
    if (prior) {
      if (prior.case_id === key && prior.admin_id === actor) return state(record);
      throw error(409, 'Action reference already used');
    }
    const previous = state(record);
    const next = { ...previous, review_state: body.action === 'dismiss' ? 'dismissed' : 'reviewed' };
    if (changesRestriction) next[body.scope + '_restricted'] = body.action === 'restrict';
    const notice = body.action === 'warn' ? message : changesRestriction
      ? (body.scope === 'community' ? 'Community participation' : 'Marketplace publication')
        + (body.action === 'restrict' ? ' is restricted. Contact AGRHI support.' : ' has been restored.')
      : null;
    await client.query(
      'UPDATE user_moderation_cases SET review_state=$2,community_restricted=$3,marketplace_restricted=$4,updated_at=now() WHERE id=$1',
      [key, next.review_state, next.community_restricted, next.marketplace_restricted],
    );
    await client.query(
      `INSERT INTO user_moderation_actions(id,case_id,admin_id,action,reason,previous_state,new_state,member_message)
       VALUES($1,$2,$3,$4,$5,$6,$7,$8)`,
      [actionId, key, actor, body.action, reason, previous, next, notice],
    );
    return next;
  });
}

function moderationVisibilityDays() {
  const days = Number(process.env.AGRHI_MODERATION_VISIBILITY_DAYS);
  return Number.isInteger(days) && days >= 1 && days <= 3650 ? days : 180;
}

function history(caseId, { cursor, limit }) {
  const params = page(cursor, limit);
  return transaction(async client => {
    const { rows } = await client.query(
      `SELECT *,created_at::text AS cursor_at FROM user_moderation_actions WHERE case_id=$1
       AND created_at >= now() - make_interval(days => $5)
       AND ($2::timestamptz IS NULL OR (created_at,id)<($2,$3::uuid))
       ORDER BY created_at DESC,id DESC LIMIT $4`,
      [id(caseId), ...params, moderationVisibilityDays()],
    );
    return pageResult(rows, params[2]);
  });
}

function notices(actor, { cursor, limit }) {
  const params = page(cursor, limit);
  return transaction(async client => {
    const { rows } = await client.query(
      `SELECT a.id,a.member_message,a.read_at,a.created_at,a.created_at::text AS cursor_at
       FROM user_moderation_actions a JOIN user_moderation_cases c ON c.id=a.case_id
       WHERE c.subject_id=$1 AND a.member_message IS NOT NULL AND a.created_at >= now() - make_interval(days => $5)
       AND ($2::timestamptz IS NULL OR (a.created_at,a.id)<($2,$3::uuid))
       ORDER BY a.created_at DESC,a.id DESC LIMIT $4`,
      [actor, ...params, moderationVisibilityDays()],
    );
    return pageResult(rows, params[2]);
  });
}

function readNotice(actor, noticeId) {
  return transaction(async client => {
    const result = await client.query(
      `UPDATE user_moderation_actions a SET read_at=COALESCE(read_at,now())
       FROM user_moderation_cases c WHERE a.case_id=c.id AND c.subject_id=$1 AND a.id=$2
         AND a.member_message IS NOT NULL AND a.created_at >= now() - make_interval(days => $3)`,
      [actor, id(noticeId), moderationVisibilityDays()],
    );
    if (!result.rowCount) throw error(404, 'Notice unavailable');
  });
}

module.exports = {
  action, block, caseReports, error, history, listBlocks, listCases, lockAccount, lockPairs, notices,
  readNotice, requireCommunityParticipation, submitReport, transaction, unblock,
};
