const fs = require("node:fs/promises");
const path = require("node:path");
const { Pool } = require("pg");
const deletion = require("./accountDeletionServices");

const ownedImageQueries = [
  "SELECT image_id FROM farmer_products WHERE farmer_id=$1",
  "SELECT image_id FROM retailer_products WHERE retailer_id IN (SELECT retailer_id FROM retailers WHERE user_id=$1)",
  "SELECT image_id FROM retailers WHERE user_id=$1",
  "SELECT image_id FROM disease_analysis_results WHERE user_id=$1",
];
const imageConsumers = [
  "farmer_products",
  "retailer_products",
  "retailers",
  "disease_analysis_results",
];
const safeStoragePath =
  /^\/uploads\/((?:profile_images|product_image|shop_images|images|community\/(?:images|thumbnails|videos\/(?:raw|compressed)))\/[a-z0-9_.-]+)$/i;
const safelyLogged = new Set([
  "unsupported_media",
  "unverified_storage",
  "unverified_inventory",
  "worker_permissions",
]);
const inventory = {
  users_auth: [
    "user_terms_acceptances",
    "user_details",
    "community_follows",
    "community_posts",
    "post_comments",
    "post_likes",
    "farms",
    "user_crops",
    "disease_analysis_results",
    "farmer_products",
    "farmer_shop_place",
    "retailers",
    "feedback",
    "chat_sessions",
    "password_reset_tokens",
    "email_otp_verifications",
    "content_reports",
    "content_moderation",
    "moderation_actions",
    "moderation_settings",
    "user_blocks",
    "user_reports",
    "user_moderation_cases",
    "user_moderation_actions",
    "account_deletion_challenges",
    "account_deletion_requests",
  ],
  user_details: ["farmer_products", "farmer_shop_place", "retailers"],
  community_posts: ["post_comments", "post_likes"],
  post_comments: ["post_comments"],
  farms: [
    "user_crops",
    "farms_soil_types",
    "farm_irrigation",
    "farms_water_src",
  ],
  user_crops: ["disease_analysis_results"],
  retailers: ["retailer_products"],
  farmer_products: [],
  retailer_products: [],
  disease_analysis_results: [],
  chat_sessions: ["chat_messages"],
  images: imageConsumers,
  content_moderation: ["moderation_actions"],
  user_moderation_cases: ["user_reports", "user_moderation_actions"],
};

async function assertInventory(client) {
  const { rows } = await client.query(
    `SELECT parent.relname AS parent,child.relname AS child,n.nspname AS schema,c.confdeltype AS delete_action
     FROM pg_catalog.pg_constraint c JOIN pg_catalog.pg_class parent ON parent.oid=c.confrelid
     JOIN pg_catalog.pg_class child ON child.oid=c.conrelid
     JOIN pg_catalog.pg_namespace n ON n.oid=child.relnamespace
     WHERE c.contype='f' AND parent.oid IN (
       SELECT to_regclass('public.'||name) FROM unnest($1::text[]) AS names(name)
     )`,
    [Object.keys(inventory)],
  );
  if (
    rows.some(
      (row) =>
        row.schema !== "public" ||
        !inventory[row.parent].includes(row.child) ||
        (row.child === "community_follows" && row.delete_action !== "c"),
    )
  ) {
    throw Object.assign(new Error("Unverified data dependency"), {
      code: "unverified_inventory",
    });
  }
}

function storageKey(url) {
  if (!url || url === "no-image" || url === "/uploads/images/pending")
    return null;
  const match = safeStoragePath.exec(url);
  if (
    !match ||
    match[1]
      .split("/")
      .some((part) => part === ".." || part === "." || /[. ]$/.test(part))
  ) {
    throw Object.assign(new Error("Unsupported media reference"), {
      code: "unsupported_media",
    });
  }
  return match[1];
}

async function removeLocalFile(root, key) {
  if (storageKey("/uploads/" + key) !== key)
    throw new Error("Invalid stored media key");
  if (!path.isAbsolute(root))
    throw Object.assign(new Error("Invalid upload root"), {
      code: "unverified_storage",
    });
  const rootInfo = await fs.lstat(root);
  if (!rootInfo.isDirectory() || rootInfo.isSymbolicLink())
    throw new Error("Unsafe upload root");
  const canonicalRoot = await fs.realpath(root);
  const parts = key.split("/");
  let target = canonicalRoot;
  try {
    for (let index = 0; index < parts.length; index++) {
      target = path.join(target, parts[index]);
      const stat = await fs.lstat(target);
      if (
        stat.isSymbolicLink() ||
        (index === parts.length - 1 ? !stat.isFile() : !stat.isDirectory())
      ) {
        throw new Error("Unsafe media entry");
      }
    }
    const real = await fs.realpath(target);
    const relative = path.relative(canonicalRoot, real);
    if (!relative || relative.startsWith("..") || path.isAbsolute(relative))
      throw new Error("Unsafe media location");
    await fs.unlink(real);
  } catch (failure) {
    // Only a missing leaf is a successful replay. A missing mount or parent
    // directory cannot establish that its contents were actually removed.
    if (failure.code !== "ENOENT" || target !== path.join(canonicalRoot, key)) throw failure;
  }
}

// Check destructive privileges and RLS visibility before ending account access.
// The API role can update a queue row without being able to erase its contents.
async function checkWorkerAccess(client) {
  const deletes = [
    "users_auth", "user_details", "community_posts", "post_comments", "post_likes",
    "content_reports", "chat_messages", "chat_sessions", "retailer_products",
    "farms_soil_types", "farm_irrigation", "farms_water_src", "farms", "user_crops",
    "farmer_products", "farmer_shop_place", "retailers", "disease_analysis_results",
    "images", "feedback", "password_reset_tokens", "email_otp_verifications",
    "account_deletion_media",
  ];
  const updates = {
    users_auth: ["deletion_started_at"],
    community_posts: ["user_id", "content", "media_url", "media_type", "video_thumbnail",
      "video_duration", "is_processing", "comments_count", "likes_count"],
    post_comments: ["parent_comment_id"],
    content_moderation: ["admin_remarks", "report_count"],
    moderation_actions: ["remarks"],
    user_moderation_actions: ["reason", "member_message", "read_at"],
  };
  const denied = await client.query(
    `SELECT 1 FROM unnest($1::text[] || ARRAY(SELECT jsonb_object_keys($2::jsonb))) AS t(name)
     CROSS JOIN LATERAL (SELECT to_regclass('public.'||name) AS rel) r
     WHERE rel IS NULL OR row_security_active(rel) OR NOT has_table_privilege(rel,'SELECT')
        OR (name=ANY($1) AND NOT has_table_privilege(rel,'DELETE'))
        OR EXISTS (SELECT 1 FROM jsonb_array_elements_text($2::jsonb->name) AS cols(col)
                   WHERE NOT has_column_privilege(rel,col,'UPDATE'))
        OR (name='images' AND NOT has_any_column_privilege(rel,'UPDATE'))
        OR (name='account_deletion_media' AND NOT has_table_privilege(rel,'INSERT'))
     LIMIT 1`,
    [deletes, JSON.stringify(updates)],
  );
  if (denied.rowCount) {
    throw Object.assign(new Error("Deletion role unavailable"), { code: "worker_permissions" });
  }
}

async function claim(client, id, userId) {
  await checkWorkerAccess(client);
  await assertInventory(client);
  const guards = await client.query(
    `SELECT count(*)::int AS installed FROM pg_catalog.pg_trigger
     WHERE tgname='account_deletion_parent_guard' AND tgenabled IN ('O','A')
       AND tgrelid IN ('public.user_crops'::regclass, 'public.farm_irrigation'::regclass,
                       'public.farms_soil_types'::regclass, 'public.farms_water_src'::regclass,
                       'public.chat_messages'::regclass)`,
  );
  if (guards.rows[0].installed !== 5) {
    throw Object.assign(new Error("Missing deletion write guards"), { code: "unverified_inventory" });
  }
  const identity = await client.query(
    "SELECT user_id FROM users_auth WHERE user_id=$1 AND deletion_started_at IS NULL FOR UPDATE SKIP LOCKED",
    [userId],
  );
  if (!identity.rowCount) {
    // A still-running upload holds the account lock. Let other due jobs run.
    await client.query(
      "UPDATE account_deletion_requests SET next_attempt_at=now()+interval '5 seconds' WHERE id=$1",
      [id],
    );
    return;
  }
  await client.query(
    "UPDATE users_auth SET deletion_started_at=now() WHERE user_id=$1",
    [userId],
  );
  await client.query(
    "UPDATE account_deletion_requests SET state='processing',updated_at=now(),failure=NULL WHERE id=$1",
    [id],
  );
}

async function removeRecords(client, request) {
  await assertInventory(client);
  const owner = [request.user_id];
  const direct = await client.query(
    `SELECT pic_url AS url FROM user_details WHERE user_id=$1
     UNION SELECT media_url FROM community_posts WHERE user_id=$1
     UNION SELECT video_thumbnail FROM community_posts WHERE user_id=$1`,
    owner,
  );
  const images = await client.query(
    `SELECT image_id,image_url FROM images WHERE image_id IN (${ownedImageQueries.join(" UNION ")}) FOR UPDATE`,
    owner,
  );
  const candidates = new Set(direct.rows.map((row) => row.url));
  const affectedPosts = await client.query(
    "SELECT DISTINCT post_id AS id FROM post_comments WHERE user_id=$1 UNION SELECT post_id FROM post_likes WHERE user_id=$1",
    owner,
  );

  // Preserve surviving replies even when a removed comment was their parent.
  await client.query(
    `UPDATE post_comments survivor SET parent_comment_id=NULL
     FROM post_comments removed WHERE survivor.parent_comment_id=removed.id
     AND removed.user_id=$1 AND survivor.user_id<>$1`,
    owner,
  );
  await client.query("DELETE FROM post_comments WHERE user_id=$1", owner);
  await client.query("DELETE FROM post_likes WHERE user_id=$1", owner);
  const ownedPosts = await client.query(
    "SELECT id FROM community_posts WHERE user_id=$1",
    owner,
  );
  await client.query(
    `UPDATE community_posts p SET user_id=NULL,content='',media_url=NULL,media_type='none',
       video_thumbnail=NULL,video_duration=NULL,is_processing=false
     WHERE user_id=$1 AND EXISTS (SELECT 1 FROM post_comments c WHERE c.post_id=p.id)`,
    owner,
  );
  await client.query("DELETE FROM community_posts WHERE user_id=$1", owner);
  const recountIds = [
    ...new Set(
      [...affectedPosts.rows, ...ownedPosts.rows].map((row) => row.id),
    ),
  ];
  await client.query(
    `UPDATE community_posts p SET comments_count=(SELECT count(*) FROM post_comments c WHERE c.post_id=p.id),
       likes_count=(SELECT count(*) FROM post_likes l WHERE l.post_id=p.id)
     WHERE p.id=ANY($1::bigint[])`,
    [recountIds],
  );

  // Clear legacy moderation notes associated with this account and remove reports
  // whose subject data is being removed. Case action type/status remain auditable.
  await client.query(
    `UPDATE moderation_actions a SET remarks=NULL FROM content_moderation m
     WHERE a.moderation_id=m.id AND (a.admin_id=$1 OR m.content_owner_id=$1)`,
    owner,
  );
  await client.query(
    `UPDATE user_moderation_actions SET reason='Former moderator',member_message=NULL,read_at=NULL
     WHERE admin_id=$1`,
    owner,
  );
  await client.query(
    `DELETE FROM content_reports r USING content_moderation m
     WHERE r.content_type=m.content_type AND r.content_id=m.content_id AND m.content_owner_id=$1`,
    owner,
  );
  await client.query(
    "UPDATE content_moderation SET admin_remarks=NULL WHERE content_owner_id=$1 OR reviewed_by=$1",
    owner,
  );
  const affectedReports = await client.query(
    "DELETE FROM content_reports WHERE reporter_id=$1 RETURNING content_type,content_id",
    owner,
  );
  const reportKeys = affectedReports.rows;
  if (reportKeys.length) {
    await client.query(
      `UPDATE content_moderation m SET report_count=(SELECT count(*) FROM content_reports r
        WHERE r.content_type=m.content_type AND r.content_id=m.content_id)
       WHERE EXISTS (SELECT 1 FROM jsonb_to_recordset($1::jsonb) AS k(content_type text,content_id text)
         WHERE m.content_type=k.content_type AND m.content_id=k.content_id)`,
      [JSON.stringify(reportKeys)],
    );
  }
  await client.query(
    "UPDATE content_moderation SET report_count=0 WHERE content_owner_id=$1",
    owner,
  );

  const cropOwner = await client.query(
    `SELECT 1 FROM pg_catalog.pg_attribute WHERE attrelid='public.user_crops'::regclass
     AND attname='user_id' AND attnum>0 AND NOT attisdropped`,
  );
  if (cropOwner.rowCount) {
    const sharedFarm = await client.query(
      "SELECT 1 FROM user_crops c JOIN farms f USING(farm_id) WHERE f.user_id=$1 AND c.user_id IS DISTINCT FROM $1 LIMIT 1",
      owner,
    );
    if (sharedFarm.rowCount)
      throw Object.assign(new Error("Shared farm requires review"), {
        code: "unverified_inventory",
      });
  }
  await client.query(
    "DELETE FROM chat_messages WHERE session_id IN (SELECT session_id FROM chat_sessions WHERE user_id=$1)",
    owner,
  );
  await client.query(
    "DELETE FROM retailer_products WHERE retailer_id IN (SELECT retailer_id FROM retailers WHERE user_id=$1)",
    owner,
  );
  for (const table of [
    "farms_soil_types",
    "farm_irrigation",
    "farms_water_src",
  ]) {
    await client.query(
      `DELETE FROM ${table} WHERE farm_id IN (SELECT farm_id FROM farms WHERE user_id=$1)`,
      owner,
    );
  }
  await client.query(
    "DELETE FROM disease_analysis_results WHERE user_id=$1",
    owner,
  );
  await client.query(
    cropOwner.rowCount
      ? "DELETE FROM user_crops WHERE user_id=$1"
      : "DELETE FROM user_crops WHERE farm_id IN (SELECT farm_id FROM farms WHERE user_id=$1)",
    owner,
  );
  await client.query("DELETE FROM farmer_products WHERE farmer_id=$1", owner);
  await client.query("DELETE FROM farmer_shop_place WHERE farmer_id=$1", owner);
  for (const table of [
    "farms",
    "retailers",
    "chat_sessions",
    "feedback",
    "password_reset_tokens",
    "email_otp_verifications",
    "user_details",
  ]) {
    await client.query(`DELETE FROM ${table} WHERE user_id=$1`, owner);
  }
  // Known shared references are protected. Other image FKs must be reconciled by
  // the approved inventory before enabling this worker.
  for (const image of images.rows) {
    const references = imageConsumers
      .map((table) => `EXISTS (SELECT 1 FROM ${table} WHERE image_id=$1)`)
      .join(" OR ");
    const removed = await client.query(
      `DELETE FROM images WHERE image_id=$1 AND NOT (${references}) RETURNING image_url`,
      [image.image_id],
    );
    if (removed.rowCount) candidates.add(image.image_url);
  }
  for (const url of candidates) {
    const key = storageKey(url);
    if (key)
      await client.query(
        "INSERT INTO account_deletion_media(request_id,storage_key) VALUES($1,$2) ON CONFLICT DO NOTHING",
        [request.id, key],
      );
  }
  const removed = await client.query(
    "DELETE FROM users_auth WHERE user_id=$1 AND deletion_started_at IS NOT NULL",
    owner,
  );
  if (!removed.rowCount) throw new Error("Expected frozen account is missing");
  await client.query(
    "UPDATE account_deletion_requests SET state='cleanup',initiated_by=NULL,failure=NULL,updated_at=now() WHERE id=$1",
    [request.id],
  );
}

async function cleanup(client, request, root) {
  const next = await client.query(
    "SELECT storage_key FROM account_deletion_media WHERE request_id=$1 ORDER BY storage_key LIMIT 1",
    [request.id],
  );
  const key = next.rows[0]?.storage_key;
  if (key) {
    const url = "/uploads/" + key;
    // Use a case-insensitive comparison because Windows shares case variants.
    const reference = await client.query(
      `SELECT 1 FROM images WHERE lower(image_url)=lower($1)
       UNION ALL SELECT 1 FROM user_details WHERE lower(pic_url)=lower($1)
       UNION ALL SELECT 1 FROM community_posts WHERE lower(media_url)=lower($1) OR lower(video_thumbnail)=lower($1) LIMIT 1`,
      [url],
    );
    if (!reference.rowCount) await removeLocalFile(root, key);
    await client.query(
      "DELETE FROM account_deletion_media WHERE request_id=$1 AND storage_key=$2",
      [request.id, key],
    );
    await client.query(
      "UPDATE account_deletion_requests SET failure=NULL,updated_at=now() WHERE id=$1",
      [request.id],
    );
  } else {
    await client.query(
      "UPDATE account_deletion_requests SET state='completed',failure=NULL,updated_at=now() WHERE id=$1",
      [request.id],
    );
  }
}

async function processNext({ root, sendCompletion, pool }) {
  if (!deletion.workerConfigured()) return false;
  return deletion.transaction(async (client) => {
    const selected = await client.query(
      `SELECT * FROM account_deletion_requests WHERE next_attempt_at<=now()
       AND (state<>'queued' OR channel='admin' OR ${deletion.cancellationDeadline}<=now())
       AND (state IN ('queued','processing','cleanup') OR (state='completed' AND contact_sealed IS NOT NULL))
       ORDER BY next_attempt_at,created_at LIMIT 1 FOR UPDATE SKIP LOCKED`,
    );
    const request = selected.rows[0];
    if (!request) return false;
    await client.query("SAVEPOINT deletion_step");
    try {
      // Fail a step if the worker role would silently miss rows because of RLS.
      await client.query("SET LOCAL row_security = off");
      if (request.state !== "completed") await deletion.verifyStorage(root);
      if (request.state === "queued")
        await claim(client, request.id, request.user_id);
      if (request.state === "processing") await removeRecords(client, request);
      if (request.state === "cleanup") await cleanup(client, request, root);
      if (request.state === "completed") {
        if (
          Date.now() - new Date(request.updated_at).getTime() <
          7 * 86400_000
        ) {
          await sendCompletion(deletion.unseal(request.contact_sealed));
          await client.query(
            "UPDATE account_deletion_requests SET notice_sent=true WHERE id=$1",
            [request.id],
          );
        }
        await client.query(
          "UPDATE account_deletion_requests SET contact_sealed=NULL,failure=NULL,last_retry_actor=NULL WHERE id=$1",
          [request.id],
        );
      }
    } catch (failure) {
      await client.query("ROLLBACK TO SAVEPOINT deletion_step");
      const code = safelyLogged.has(failure.code)
        ? failure.code
        : "cleanup_retry";
      await client.query(
        `UPDATE account_deletion_requests SET attempts=attempts+1,failure=$2,
           next_attempt_at=now()+interval '1 second' * least(3600, 5 * power(2,least(attempts,10)))
         WHERE id=$1`,
        [request.id, code],
      );
    }
    return true;
  }, pool);
}

async function processRequestNotice(sendRequestNotice, pool) {
  return deletion.transaction(async (client) => {
    const { rows } = await client.query(
      `SELECT id,contact_sealed,confirmation_digest,${deletion.cancellationDeadline} AS cancel_until
       FROM account_deletion_requests
       WHERE state='queued' AND request_notice_at<=now() AND ${deletion.cancellationDeadline}>now()
       ORDER BY request_notice_at LIMIT 1 FOR UPDATE SKIP LOCKED`,
    );
    const request = rows[0];
    if (!request) return;

    await client.query(
      "UPDATE account_deletion_requests SET request_notice_at=NULL WHERE id=$1",
      [request.id],
    );
    try {
      await sendRequestNotice({
        to: deletion.unseal(request.contact_sealed),
        receipt: deletion.receiptForConfirmation(request.confirmation_digest),
        cancelUntil: request.cancel_until,
      });
    } catch {
      await client.query(
        "UPDATE account_deletion_requests SET request_notice_at=clock_timestamp()+interval '5 minutes' WHERE id=$1",
        [request.id],
      );
    }
  }, pool);
}

function startWorker({ sendRequestNotice, sendCompletion, reportFailure }) {
  if (!deletion.workerConfigured()) {
    if (process.env.AGRHI_DELETION_WORKER === "enabled") {
      reportFailure("configuration", new Error("Invalid deletion worker configuration"));
    }
    return;
  }
  const root = process.env.AGRHI_DELETION_UPLOAD_ROOT;
  const connectionString = process.env.AGRHI_DELETION_WORKER_DATABASE_URL;
  const pool = connectionString
    ? new Pool({ connectionString, max: 1 })
    : undefined;
  pool?.on("error", (failure) => reportFailure("database connection", failure));
  let running = false;
  let nextHousekeeping = 0;
  const tick = setInterval(async () => {
    if (running) return;
    running = true;
    let operation = "queue processing";
    try {
      await processNext({ root, sendCompletion, pool });
      operation = "request notification";
      await processRequestNotice(sendRequestNotice, pool);
      if (Date.now() >= nextHousekeeping) {
        operation = "housekeeping";
        nextHousekeeping = Date.now() + 3600_000;
        await deletion.transaction(async (client) => {
          await client.query(
            "DELETE FROM account_deletion_rates WHERE expires_at<=now()",
          );
          await client.query(
            "DELETE FROM account_deletion_challenges WHERE expires_at<=now()",
          );
          await client.query(`DELETE FROM account_deletion_requests WHERE state IN ('completed','canceled')
            AND contact_sealed IS NULL AND updated_at<=now()-interval '30 days'`);
        }, pool);
      }
    } catch (failure) {
      reportFailure(operation, failure);
    } finally {
      running = false;
    }
  }, 3000);
  tick.unref();
}

module.exports = { processNext, processRequestNotice, startWorker, storageKey };
