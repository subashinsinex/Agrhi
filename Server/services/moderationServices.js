const { basePool } = require('../db/database');

const REASONS = new Set(['inappropriate','misleading','spam','fraud','harassment','copyright','other']);
const TARGETS = new Set(['farm_product','retail_product','community_post','community_comment']);
const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;

async function connectAdminClient() {
  const client = await basePool.connect();
  try {
    await client.query('BEGIN');
    await client.query('SET LOCAL ROLE agrhi_admin');
    return client;
  } catch (error) {
    await client.query('ROLLBACK').catch(() => {});
    client.release();
    throw error;
  }
}

async function adminQuery(text, params) {
  const client = await connectAdminClient();
  try {
    const result = await client.query(text, params);
    await client.query('COMMIT');
    return result;
  } catch (error) {
    await client.query('ROLLBACK');
    throw error;
  } finally {
    client.release();
  }
}

function validTargetId(type, id) {
  if (!type.startsWith('community_')) return UUID.test(String(id));
  if (!/^\d{1,19}$/.test(String(id))) return false;
  try { return BigInt(id) <= 9223372036854775807n; } catch (_) { return false; }
}

function canonicalTargetId(type,id) { return type.startsWith('community_') ? BigInt(id).toString() : String(id).toLowerCase(); }

async function targetInfo(client, type, id) {
  const queries = {
    farm_product: ['SELECT product_id::text AS id, farmer_id AS owner_id, product_name AS title, description FROM farmer_products WHERE product_id=$1::uuid AND is_available=true', id],
    retail_product: ['SELECT rp.product_id::text AS id, r.user_id AS owner_id, rp.product_name AS title, rp.description FROM retailer_products rp JOIN retailers r ON r.retailer_id=rp.retailer_id WHERE rp.product_id=$1::uuid AND rp.is_active=true', id],
    community_post: ["SELECT id::text AS id,user_id AS owner_id,content AS title,content AS description FROM community_posts WHERE id=$1::bigint", id],
    community_comment: ['SELECT id::text AS id,user_id AS owner_id,content AS title,content AS description FROM post_comments WHERE id=$1::bigint', id],
  };
  const result = await client.query(queries[type][0], [queries[type][1]]);
  return result.rows[0] || null;
}

async function submitReport({ reporterId, contentType, contentId, reason, description }) {
  if (!TARGETS.has(contentType) || !validTargetId(contentType, contentId)) throw Object.assign(new Error('Invalid content target'), { status: 400 });
  if (!REASONS.has(reason)) throw Object.assign(new Error('Invalid report reason'), { status: 400 });
  if (description != null && String(description).length > 1000) throw Object.assign(new Error('Description must be 1000 characters or fewer'), { status: 400 });
  contentId=canonicalTargetId(contentType,contentId);
  const client = await connectAdminClient();
  try {
    await client.query('SELECT pg_advisory_xact_lock(hashtext($1),hashtext($2))',[contentType,String(contentId)]);
    const target = await targetInfo(client, contentType, contentId);
    if (!target) throw Object.assign(new Error('Content not found'), { status: 404 });
    if (target.owner_id === reporterId) throw Object.assign(new Error('You cannot report your own content'), { status: 400 });
    const inserted = await client.query(
      `INSERT INTO content_reports(reporter_id,content_type,content_id,reason,description)
       VALUES($1::uuid,$2,$3,$4,$5) ON CONFLICT DO NOTHING RETURNING id`,
      [reporterId, contentType, String(contentId), reason, description?.trim() || null],
    );
    if (!inserted.rowCount) throw Object.assign(new Error('You have already reported this content'), { status: 409 });
    const settings = (await client.query('SELECT * FROM moderation_settings WHERE setting_key=$1', ['default'])).rows[0];
    const count = Number((await client.query('SELECT count(DISTINCT reporter_id)::int AS count FROM content_reports WHERE content_type=$1 AND content_id=$2', [contentType,String(contentId)])).rows[0].count);
    const priority = count >= settings.critical_threshold ? 'critical' : count >= settings.high_priority_threshold ? 'high' : 'normal';
    // Reports an administrator already weighed when restoring do not count again.
    await client.query('SELECT 1 FROM content_moderation WHERE content_type=$1 AND content_id=$2 FOR UPDATE',[contentType,String(contentId)]);
    const unreviewed = Number((await client.query(
      `SELECT count(DISTINCT reporter_id)::int AS count FROM content_reports
       WHERE content_type=$1 AND content_id=$2 AND created_at > COALESCE((
         SELECT max(a.created_at) FROM moderation_actions a JOIN content_moderation m ON m.id=a.moderation_id
         WHERE m.content_type=$1 AND m.content_id=$2 AND a.action='restore'), '-infinity')`,
      [contentType,String(contentId)])).rows[0].count);
    const status = unreviewed >= settings.auto_hide_threshold ? 'hidden' : 'visible';
    const mod = await client.query(
      `INSERT INTO content_moderation(content_type,content_id,content_owner_id,status,priority,report_count)
       VALUES($1,$2,$3::uuid,$4,$5,$6)
       ON CONFLICT(content_type,content_id) DO UPDATE SET
         content_owner_id=COALESCE(content_moderation.content_owner_id,EXCLUDED.content_owner_id),
         report_count=EXCLUDED.report_count,
         reviewed_by=NULL,
         reviewed_at=NULL,
         priority=CASE WHEN content_moderation.status='visible' OR content_moderation.status='hidden' THEN EXCLUDED.priority ELSE content_moderation.priority END,
         status=CASE WHEN content_moderation.status='visible' THEN EXCLUDED.status ELSE content_moderation.status END,
         updated_at=NOW() RETURNING status,priority,report_count`,
      [contentType,String(contentId),target.owner_id,status,priority,count],
    );
    await client.query('COMMIT');
    return { report_id: inserted.rows[0].id, ...mod.rows[0] };
  } catch (error) { await client.query('ROLLBACK'); throw error; }
  finally { client.release(); }
}

async function listReports({ status, priority, limit = 100, offset = 0 }) {
  const result = await adminQuery(
    `SELECT m.id AS moderation_id,m.content_type,m.content_id,m.content_owner_id,m.status,m.priority,m.report_count,m.admin_remarks,m.reviewed_by,m.reviewed_at,m.updated_at,
      CASE m.content_type
       WHEN 'farm_product' THEN (SELECT jsonb_build_object('title',product_name,'description',description,'owner_id',farmer_id) FROM farmer_products WHERE product_id=m.content_id::uuid)
       WHEN 'retail_product' THEN (SELECT jsonb_build_object('title',rp.product_name,'description',rp.description,'owner_id',r.user_id) FROM retailer_products rp JOIN retailers r ON r.retailer_id=rp.retailer_id WHERE rp.product_id=m.content_id::uuid)
       WHEN 'community_post' THEN (SELECT jsonb_build_object('title',content,'description',content,'owner_id',user_id) FROM community_posts WHERE id=m.content_id::bigint)
       WHEN 'community_comment' THEN (SELECT jsonb_build_object('title',content,'description',content,'owner_id',user_id) FROM post_comments WHERE id=m.content_id::bigint)
      END AS content,
      COALESCE((SELECT jsonb_agg(jsonb_build_object('id',r.id,'reporter_id',r.reporter_id,'reason',r.reason,'description',r.description,'created_at',r.created_at) ORDER BY r.created_at DESC) FROM content_reports r WHERE r.content_type=m.content_type AND r.content_id=m.content_id),'[]'::jsonb) AS reports
     FROM content_moderation m
     WHERE ($1::text IS NULL OR m.status=$1) AND ($2::text IS NULL OR m.priority=$2)
     ORDER BY CASE m.priority WHEN 'critical' THEN 0 WHEN 'high' THEN 1 ELSE 2 END,m.updated_at DESC
     LIMIT $3 OFFSET $4`, [status || null,priority || null,Math.min(Math.max(Number(limit)||100,1),200),Math.max(Number(offset)||0,0)]);
  return result.rows;
}

async function takeAction({ moderationId, adminId, action, remarks }) {
  const statuses = { hide:'hidden', restore:'visible', suspend:'suspended', remove:'removed' };
  if (!['review',...Object.keys(statuses),'remark'].includes(action)) throw Object.assign(new Error('Invalid moderation action'),{status:400});
  const client = await connectAdminClient();
  try {
    const before = await client.query('SELECT * FROM content_moderation WHERE id=$1::uuid FOR UPDATE',[moderationId]);
    if (!before.rowCount) throw Object.assign(new Error('Moderation item not found'),{status:404});
    const oldStatus = before.rows[0].status;
    const newStatus = statuses[action] || oldStatus;
    const changed = await client.query(
      `UPDATE content_moderation SET status=$2,admin_remarks=CASE WHEN $3::text IS NULL THEN admin_remarks ELSE $3 END,reviewed_by=$4::uuid,reviewed_at=NOW(),updated_at=NOW() WHERE id=$1::uuid RETURNING *`,
      [moderationId,newStatus,remarks?.trim() || null,adminId]);
    await client.query('INSERT INTO moderation_actions(moderation_id,admin_id,action,previous_status,new_status,remarks) VALUES($1::uuid,$2::uuid,$3,$4,$5,$6)',[moderationId,adminId,action,oldStatus,newStatus,remarks?.trim() || null]);
    await client.query('COMMIT');
    return changed.rows[0];
  } catch(error) { await client.query('ROLLBACK'); throw error; }
  finally { client.release(); }
}

async function getHistory(moderationId) {
  const result = await adminQuery('SELECT a.*,ud.name AS admin_name FROM moderation_actions a LEFT JOIN user_details ud ON ud.user_id=a.admin_id WHERE a.moderation_id=$1::uuid ORDER BY a.created_at DESC',[moderationId]);
  return result.rows;
}

async function getSettings() { return (await adminQuery("SELECT * FROM moderation_settings WHERE setting_key='default'")).rows[0]; }

async function getOwnerReportedContent(ownerId) {
  const result = await adminQuery(
    `SELECT m.id AS moderation_id,m.content_type,m.content_id,m.status,m.report_count,m.updated_at,
       CASE m.content_type
         WHEN 'farm_product' THEN (SELECT product_name FROM farmer_products WHERE product_id=m.content_id::uuid)
         WHEN 'retail_product' THEN (SELECT product_name FROM retailer_products WHERE product_id=m.content_id::uuid)
         WHEN 'community_post' THEN (SELECT content FROM community_posts WHERE id=m.content_id::bigint)
         WHEN 'community_comment' THEN (SELECT content FROM post_comments WHERE id=m.content_id::bigint)
       END AS title,
       CASE m.content_type
         WHEN 'farm_product' THEN (SELECT description FROM farmer_products WHERE product_id=m.content_id::uuid)
         WHEN 'retail_product' THEN (SELECT description FROM retailer_products WHERE product_id=m.content_id::uuid)
         WHEN 'community_post' THEN (SELECT content FROM community_posts WHERE id=m.content_id::bigint)
         WHEN 'community_comment' THEN (SELECT content FROM post_comments WHERE id=m.content_id::bigint)
       END AS description
     FROM content_moderation m
     WHERE m.content_owner_id=$1::uuid AND m.report_count>0
     ORDER BY m.updated_at DESC`, [ownerId]);
  return result.rows;
}

async function getOwnerReportedItem(moderationId, ownerId) {
  const result = await adminQuery(
    'SELECT id,content_type,content_id FROM content_moderation WHERE id=$1::uuid AND content_owner_id=$2::uuid AND report_count>0',
    [moderationId, ownerId]);
  return result.rows[0] || null;
}

async function isCommunityMediaVisible(mediaUrl) {
  const result = await adminQuery(
    `SELECT 1 FROM community_posts WHERE (media_url=$1 OR video_thumbnail=$1)
     AND content_is_publicly_visible('community_post',id::text) LIMIT 1`,
    [mediaUrl],
  );
  return result.rowCount > 0;
}

async function isProductImageVisible(imageUrl) {
  const result = await adminQuery(
    `SELECT 1 FROM farmer_products fp JOIN images i ON i.image_id=fp.image_id
     WHERE i.image_url=$1 AND content_is_publicly_visible('farm_product',fp.product_id::text)
     UNION ALL
     SELECT 1 FROM retailer_products rp JOIN images i ON i.image_id=rp.image_id
     WHERE i.image_url=$1 AND content_is_publicly_visible('retail_product',rp.product_id::text)
     LIMIT 1`,
    [imageUrl],
  );
  return result.rowCount > 0;
}

async function updateSettings({ adminId, highPriorityThreshold, autoHideThreshold, criticalThreshold }) {
  const values=[Number(highPriorityThreshold),Number(autoHideThreshold),Number(criticalThreshold)];
  if(values.some(v=>!Number.isInteger(v)||v<1)||values[0]>values[1]||values[1]>values[2]) throw Object.assign(new Error('Thresholds must be positive integers in ascending order'),{status:400});
  const client=await connectAdminClient();
  try {
    const result=await client.query("UPDATE moderation_settings SET high_priority_threshold=$1,auto_hide_threshold=$2,critical_threshold=$3,updated_by=$4::uuid,updated_at=NOW() WHERE setting_key='default' RETURNING *",[...values,adminId]);
    await client.query(
      `UPDATE content_moderation m SET
         report_count=c.report_count,
         priority=CASE WHEN c.report_count >= $3 THEN 'critical' WHEN c.report_count >= $1 THEN 'high' ELSE 'normal' END,
         status=CASE WHEN c.decision='hide' OR c.unreviewed >= $2 THEN 'hidden' ELSE 'visible' END,
         updated_at=NOW()
       FROM (
         SELECT r.content_type,r.content_id,d.action AS decision,count(DISTINCT r.reporter_id)::int AS report_count,
           (count(DISTINCT r.reporter_id) FILTER (WHERE d.action IS DISTINCT FROM 'restore' OR r.created_at > d.created_at))::int AS unreviewed
         FROM content_reports r
         JOIN content_moderation cm ON cm.content_type=r.content_type AND cm.content_id=r.content_id
         LEFT JOIN LATERAL (
           SELECT action,created_at FROM moderation_actions
           WHERE moderation_id=cm.id AND action IN ('hide','restore') ORDER BY created_at DESC LIMIT 1
         ) d ON TRUE
         GROUP BY r.content_type,r.content_id,d.action
       ) c
       WHERE m.content_type=c.content_type AND m.content_id=c.content_id AND m.status IN ('visible','hidden')`, values);
    await client.query('COMMIT'); return result.rows[0];
  } catch(e){await client.query('ROLLBACK');throw e} finally{client.release()}
}

module.exports={submitReport,listReports,takeAction,getHistory,getSettings,updateSettings,isCommunityMediaVisible,isProductImageVisible,getOwnerReportedContent,getOwnerReportedItem};
