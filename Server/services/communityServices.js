const path = require("path");
const fs = require("fs");
const ffmpeg = require("fluent-ffmpeg");
const ffmpegPath = require("ffmpeg-static");
const ffprobePath = require("ffprobe-static").path;
const { query, basePool } = require("../db/database");
const userSafety = require("./userSafetyServices");
const media = require("./communityMedia");

ffmpeg.setFfmpegPath(ffmpegPath);
ffmpeg.setFfprobePath(ffprobePath);

// ─── Ensure Upload Folders ────────────────────────────────────────

for (const dir of ["images", "videos/raw", "videos/compressed", "thumbnails"]) {
  fs.mkdirSync(path.join(media.root, dir), { recursive: true });
}

// ─── Row Normalizer ───────────────────────────────────────────────
// Ensures booleans and integers are always the correct JS type
// regardless of how the pg driver serializes them.

const normalizePost = (row) => ({
  ...row,
  likes_count: parseInt(row.likes_count) || 0,
  comments_count: parseInt(row.comments_count) || 0,
  video_duration:
    row.video_duration != null ? parseInt(row.video_duration) : null,
  is_liked_by_me: row.is_liked_by_me === true || row.is_liked_by_me === "true",
  is_my_post: row.is_my_post === true || row.is_my_post === "true",
  is_processing: row.is_processing === true || row.is_processing === "true",
});

// ─── Video Helpers ────────────────────────────────────────────────

const generateThumbnail = (videoPath, thumbFilename) => {
  return new Promise((resolve, reject) => {
    ffmpeg(videoPath)
      .screenshots({
        timestamps: ["00:00:01"],
        filename: thumbFilename,
        folder: path.join(media.root, "thumbnails"),
        size: "480x?",
      })
      .on("end", resolve)
      .on("error", reject);
  });
};

const getVideoDuration = (videoPath) => {
  return new Promise((resolve, reject) => {
    ffmpeg.ffprobe(videoPath, (err, metadata) => {
      if (err) reject(err);
      else resolve(Math.round(metadata.format.duration));
    });
  });
};

// ─── Background Video Processor ──────────────────────────────────

const _processVideoInBackground = async (postId, file, userId) => {
  const name = path.parse(file.filename).name;
  const rawUrl = media.prefix + "videos/raw/" + file.filename;
  const compressed = "videos/compressed/compressed_" + name + ".mp4";
  const thumbnail = "thumb_" + name + ".jpg";
  const videoUrl = media.prefix + compressed;
  const thumbUrl = media.prefix + "thumbnails/" + thumbnail;
  let workerClient;
  try {
    if (process.env.AGRHI_DELETION_SECRET) {
      workerClient = await basePool.connect();
      await workerClient.query('BEGIN');
      const active = await workerClient.query(
        'SELECT 1 FROM users_auth WHERE user_id=$1 AND deletion_started_at IS NULL FOR KEY SHARE',
        [userId],
      );
      if (!active.rowCount) return;
    }
    const compressedPath = path.join(media.root, compressed);
    await fs.promises.rename(file.path, compressedPath);
    const duration = await getVideoDuration(compressedPath);
    if (!Number.isFinite(duration) || duration > 35) throw new Error("Invalid video duration");
    await generateThumbnail(compressedPath, thumbnail);

    const updated = await query(
      `UPDATE community_posts
       SET media_url=$1, video_thumbnail=$2, video_duration=$3, is_processing=false
       WHERE id=$4 AND media_url=$5 AND is_processing`,
      [videoUrl, thumbUrl, duration, postId, rawUrl],
    );
    if (!updated.rowCount) await Promise.all([videoUrl, thumbUrl].map(media.removeRetired));
  } catch (err) {
    console.error("Community video processing failed", { postId, code: err.code });
    // A lost success response must never reset an already published video.
    await query(
      `UPDATE community_posts
       SET is_processing = false, media_url = NULL, media_type = 'none'
       WHERE id=$1 AND media_url=$2 AND is_processing`,
      [postId, rawUrl],
    );
    await Promise.all([rawUrl, videoUrl, thumbUrl].map(media.removeRetired));
  } finally {
    if (workerClient) {
      try { await workerClient.query('ROLLBACK'); workerClient.release(); }
      catch { workerClient.release(true); }
    }
  }
};

// ─── Post Services ────────────────────────────────────────────────

const getPosts = async (userId, page = 1, limit = 10, category) => {
  const pageNum = Math.max(1, parseInt(page, 10) || 1);
  const limitNum = Math.min(100, Math.max(1, parseInt(limit, 10) || 10));
  const offset = (pageNum - 1) * limitNum;
  const params = [userId];

  let baseQuery = `
    SELECT
      cp.id, cp.user_id AS author_user_id, cp.content, cp.category,
      cp.media_url, cp.media_type,
      cp.video_thumbnail, cp.video_duration, cp.is_processing,
      cp.likes_count, cp.comments_count, cp.created_at,
      CASE
        WHEN cp.user_id IS NULL THEN 'Deleted account'
        ELSE NULLIF(BTRIM(ud.name), '')
      END AS author_name,
      ud.pic_url  AS author_pic,
      EXISTS (
        SELECT 1 FROM post_likes pl
        WHERE pl.post_id = cp.id AND pl.user_id = $1::uuid
      ) AS is_liked_by_me,
      COALESCE(cp.user_id = $1::uuid, false) AS is_my_post
    FROM community_posts cp
    LEFT JOIN user_details ud ON ud.user_id = cp.user_id
    WHERE content_is_publicly_visible('community_post', cp.id::text)
      AND NOT user_pair_blocked($1::uuid, cp.user_id)
  `;

  if (category && category !== "all") {
    params.push(category);
    baseQuery += ` AND cp.category = $${params.length}`;
  }

  baseQuery += ` ORDER BY cp.created_at DESC, cp.id DESC LIMIT $${params.length + 1} OFFSET $${params.length + 2}`;
  params.push(limitNum, offset);

  const { rows } = await query(baseQuery, params);

  // The feed query applies account blocks and moderation before we look up
  // display names for visible posts whose author profile is private to the viewer.
  const authorIds = [...new Set(rows
    .filter(row => row.author_user_id && row.author_name == null)
    .map(row => row.author_user_id))];
  const displayNames = new Map();
  if (authorIds.length > 0) {
    const { rows: authors } = await basePool.query(
      `SELECT user_id, NULLIF(BTRIM(name), '') AS display_name
       FROM public.user_details WHERE user_id = ANY($1::uuid[])`,
      [authorIds],
    );
    for (const author of authors) {
      displayNames.set(author.user_id, author.display_name);
    }
  }

  return rows.map(row => normalizePost({
    ...row,
    author_name: row.author_name ?? displayNames.get(row.author_user_id) ?? 'Community member',
  }));
};

async function getVisibleAuthor(client, viewer, postId) {
  if (!/^\d{1,19}$/.test(String(postId)) || BigInt(postId) > 9223372036854775807n) {
    throw userSafety.error(404, 'Community member unavailable');
  }
  const { rows: [author] } = await client.query(
    `SELECT cp.user_id, COALESCE(NULLIF(BTRIM(ud.name), ''), 'Community member') AS name,
           NULLIF(NULLIF(BTRIM(ud.pic_url), ''), 'no-image') AS photo_url,
           uc.category AS category,
           cp.user_id = $1::uuid AS is_self
     FROM public.community_posts cp
     JOIN public.user_details ud ON ud.user_id = cp.user_id
     LEFT JOIN public.user_category uc ON uc.category_id = ud.category_id
     WHERE cp.id = $2
       AND content_is_publicly_visible('community_post', cp.id::text)
       AND NOT user_pair_blocked($1::uuid, cp.user_id)`,
    [viewer, postId],
  );
  if (!author) throw userSafety.error(404, 'Community member unavailable');
  return author;
}

async function followStorageReady(client) {
  const { rows: [schema] } = await client.query(
    "SELECT to_regclass('public.community_follows') IS NOT NULL AS available",
  );
  return schema.available;
}

const getMember = (viewer, postId, page = 1) => userSafety.transaction(async client => {
  const author = await getVisibleAuthor(client, viewer, postId);
  await userSafety.lockPairs(client, viewer, [author.user_id]);
  const current = await getVisibleAuthor(client, viewer, postId);
  if (current.user_id !== author.user_id) throw userSafety.error(404, 'Community member unavailable');
  const pageSize = 10;
  const currentPage = Math.min(10000, Math.max(1, parseInt(page, 10) || 1));
  const { rows } = await client.query(
    `SELECT cp.id, cp.user_id AS author_user_id, cp.content, cp.category,
           cp.media_url, cp.media_type, cp.video_thumbnail, cp.video_duration,
           cp.is_processing, cp.likes_count, cp.comments_count, cp.created_at,
           cp.user_id = $1::uuid AS is_my_post,
           EXISTS (SELECT 1 FROM post_likes pl
                   WHERE pl.post_id = cp.id AND pl.user_id = $1::uuid) AS is_liked_by_me
     FROM public.community_posts cp
     WHERE cp.user_id = $2::uuid
       AND content_is_publicly_visible('community_post', cp.id::text)
       AND NOT user_pair_blocked($1::uuid, cp.user_id)
     ORDER BY cp.created_at DESC, cp.id DESC
     LIMIT $3 OFFSET $4`,
    [viewer, author.user_id, pageSize + 1, (currentPage - 1) * pageSize],
  );
  const followingAvailable = !current.is_self && await followStorageReady(client);
  const following = followingAvailable && (await client.query(
    `SELECT 1 FROM public.community_follows
     WHERE follower_id = $1 AND followed_id = $2
       AND NOT user_pair_blocked($1::uuid, $2::uuid)`,
    [viewer, current.user_id],
  )).rowCount > 0;
  return {
    ...current,
    following_available: followingAvailable,
    is_following: following,
    posts: rows.slice(0, pageSize).map(post => normalizePost({
      ...post, author_name: current.name,
    })),
    has_more: rows.length > pageSize,
  };
});

const setMemberFollow = (viewer, postId, following) => userSafety.transaction(async client => {
  const author = await getVisibleAuthor(client, viewer, postId);
  if (author.is_self) throw userSafety.error(400, 'You cannot follow your own account');
  await userSafety.lockPairs(client, viewer, [author.user_id]);
  const current = await getVisibleAuthor(client, viewer, postId);
  if (current.user_id !== author.user_id) throw userSafety.error(404, 'Community member unavailable');
  if (!await followStorageReady(client)) {
    throw userSafety.error(503, 'Following is temporarily unavailable.');
  }
  if (following) {
    await client.query(
      'INSERT INTO public.community_follows (follower_id, followed_id) VALUES ($1, $2) ON CONFLICT DO NOTHING',
      [viewer, author.user_id],
    );
  } else {
    await client.query(
      'DELETE FROM public.community_follows WHERE follower_id = $1 AND followed_id = $2',
      [viewer, author.user_id],
    );
  }
  return { is_following: following };
});

const createPost = async (userId, content, category, file) => {
  // CPU work stays outside the safety lock and database transaction.
  const prepared = file ? await media.prepare(file) : null;
  const mediaUrl = prepared ? media.prefix + prepared.relative : null;
  const finalPath = prepared && path.join(media.root, prepared.relative);
  const isVideo = prepared?.type === "video";
  let published = false;
  let post;
  try {
    await userSafety.transaction(async client => {
      await userSafety.requireCommunityParticipation(client, userId);
      if (file) {
        await fs.promises.rename(file.path, finalPath);
        published = true;
      }
      const result = await client.query(
        `INSERT INTO community_posts
           (user_id, content, category, media_url, media_type,
            video_thumbnail, video_duration, is_processing)
         VALUES ($1::uuid, $2, $3, $4, $5, NULL, NULL, $6)
         RETURNING *`,
        [userId, content, category || "general", mediaUrl, prepared?.type ?? "none", isVideo],
      );
      post = result.rows[0];
      if (!post) throw new Error("Post was not created");
    });
  } catch (error) {
    if (!published) throw error;
    if (!post) {
      await media.cleanup(finalPath);
      throw error;
    }
    // INSERT returned but COMMIT did not. Reacquire the same transaction lock
    // before reading on a new transaction. An unavailable DB must leave files intact.
    const confirmed = await userSafety.transaction(async client => {
      await userSafety.lockAccount(client, userId);
      const result = await client.query(
        "SELECT 1 FROM community_posts WHERE id=$1 AND user_id=$2 AND media_url=$3",
        [post.id, userId, mediaUrl],
      );
      return result.rowCount > 0;
    });
    if (!confirmed) {
      await media.cleanup(finalPath);
      throw error;
    }
  }
  if (isVideo) {
    _processVideoInBackground(post.id, { ...file, path: finalPath }, userId).catch((err) =>
      console.error("Unhandled bg video error:", err),
    );
  }
  return normalizePost(post);
};

const deletePost = async (userId, postId) => {
  const result = await query(
    `DELETE FROM community_posts
     WHERE id = $1 AND user_id = $2::uuid
     RETURNING id, media_url, video_thumbnail`,
    [postId, userId],
  );

  if (result.rows.length === 0)
    throw new Error("Not authorized or post not found");

  const { media_url, video_thumbnail } = result.rows[0];
  await Promise.all([media_url, video_thumbnail].map(media.removeRetired));
  return result.rows[0];
};

// ─── Like Services ────────────────────────────────────────────────

const toggleLike = async (userId, postId) => {
  const client = await basePool.connect();
  try {
    await client.query('BEGIN');
    await client.query('SET LOCAL ROLE agrhi_admin');
    await userSafety.requireCommunityParticipation(client, userId);

    // Lock the post so concurrent toggles cannot desynchronize its counter.
    const post = await client.query(
      `SELECT id, user_id FROM community_posts
       WHERE id = $1
         AND content_is_publicly_visible('community_post', id::text)
       FOR UPDATE`,
      [postId],
    );
    if (!post.rowCount) throw userSafety.error(404, 'Post or comment unavailable');
    await requireInteraction(client, userId, [post.rows[0].user_id]);

    const removed = await client.query(
      `DELETE FROM post_likes
       WHERE post_id = $1 AND user_id = $2::uuid
       RETURNING id`,
      [postId, userId],
    );

    if (removed.rowCount) {
      await client.query(
        `UPDATE community_posts
         SET likes_count = GREATEST(likes_count - 1, 0)
         WHERE id = $1`,
        [postId],
      );
      await client.query('COMMIT');
      return { liked: false };
    }

    const inserted = await client.query(
      `INSERT INTO post_likes (post_id, user_id)
       VALUES ($1, $2::uuid)
       ON CONFLICT (post_id, user_id) DO NOTHING
       RETURNING id`,
      [postId, userId],
    );

    if (inserted.rowCount) {
      await client.query(
        `UPDATE community_posts SET likes_count = likes_count + 1 WHERE id = $1`,
        [postId],
      );
    }

    await client.query('COMMIT');
    return { liked: true };
  } catch (error) {
    await client.query('ROLLBACK').catch(() => {});
    throw error;
  } finally {
    client.release();
  }
};

// ─── Comment Services ─────────────────────────────────────────────

const getComments = async (userId, postId) => {
  const result = await query(
    `WITH RECURSIVE accessible_post AS (
      SELECT id FROM community_posts WHERE id=$1
        AND content_is_publicly_visible('community_post',id::text)
        AND NOT user_pair_blocked($2::uuid,user_id)
    ), visible AS MATERIALIZED (
      SELECT pc.* FROM post_comments pc JOIN accessible_post p ON p.id=pc.post_id
      WHERE content_is_publicly_visible('community_comment',pc.id::text)
        AND NOT user_pair_blocked($2::uuid,pc.user_id)
    ), thread AS (
      SELECT * FROM visible WHERE parent_comment_id IS NULL
      UNION ALL
      SELECT v.* FROM visible v JOIN thread t ON t.id=v.parent_comment_id
    )
    SELECT
      pc.id, pc.user_id AS author_user_id, pc.parent_comment_id, pc.content, pc.created_at,
      ud.name    AS author_name,
      ud.pic_url AS author_pic,
      (pc.user_id = $2::uuid) AS is_my_comment
     FROM accessible_post p
     LEFT JOIN thread pc ON pc.post_id=p.id
     LEFT JOIN user_details ud ON ud.user_id = pc.user_id
     ORDER BY pc.created_at ASC, pc.id ASC`,
    [postId, userId],
  );
  if (!result.rowCount) throw userSafety.error(404, 'Post or comment unavailable');
  return result.rows.filter(row => row.id !== null).map((row) => ({
    ...row,
    // ✅ normalize bool here too
    is_my_comment: row.is_my_comment === true || row.is_my_comment === "true",
  }));
};

async function requireInteraction(client, actor, subjects) {
  await userSafety.lockPairs(client, actor, subjects);
  const result = await client.query(
    'SELECT 1 FROM unnest($2::uuid[]) AS subject(id) WHERE user_pair_blocked($1,subject.id) LIMIT 1',
    [actor, subjects],
  );
  if (result.rowCount) throw userSafety.error(404, 'Post or comment unavailable');
}

const addComment = (userId, postId, content, parentCommentId = null) =>
  userSafety.transaction(async client => {
    await userSafety.requireCommunityParticipation(client, userId);
    const post = (await client.query(
      "SELECT user_id FROM community_posts WHERE id=$1 AND content_is_publicly_visible('community_post',id::text) FOR UPDATE",
      [postId],
    )).rows[0];
    if (!post) throw userSafety.error(404, 'Post or comment unavailable');
    const subjects = [post.user_id];
    if (parentCommentId != null) {
      const lineage = await client.query(
        `WITH RECURSIVE ancestors AS (
           SELECT id,user_id,parent_comment_id FROM post_comments WHERE id=$1 AND post_id=$2
           UNION
           SELECT p.id,p.user_id,p.parent_comment_id FROM post_comments p
           JOIN ancestors a ON p.id=a.parent_comment_id WHERE p.post_id=$2
         ) SELECT user_id,content_is_publicly_visible('community_comment',id::text) AS visible FROM ancestors`,
        [parentCommentId, postId],
      );
      if (!lineage.rowCount || lineage.rows.some(comment => !comment.visible)) {
        throw userSafety.error(404, 'Post or comment unavailable');
      }
      subjects.push(...lineage.rows.map(comment => comment.user_id));
    }
    await requireInteraction(client, userId, subjects);
    const result = await client.query(
      `INSERT INTO post_comments (post_id,user_id,parent_comment_id,content) VALUES ($1,$2,$3,$4)
       RETURNING id,user_id AS author_user_id,parent_comment_id,content,created_at`,
      [postId, userId, parentCommentId, content],
    );
    await client.query('UPDATE community_posts SET comments_count=comments_count+1 WHERE id=$1', [postId]);
    return result.rows[0];
  });

const deleteComment = async (userId, postId, commentId) => {
  const result = await query(
    `WITH target AS (
       SELECT id FROM post_comments WHERE id=$1 AND post_id=$2 AND user_id=$3::uuid
     ), deleted AS (
       DELETE FROM post_comments pc
       WHERE pc.post_id=$2 AND (pc.id IN (SELECT id FROM target) OR pc.parent_comment_id IN (SELECT id FROM target))
       RETURNING pc.id
     ) SELECT count(*)::int AS deleted_count FROM deleted`,
    [commentId, postId, userId],
  );
  const deletedCount = result.rows[0]?.deleted_count || 0;
  if (!deletedCount)
    throw new Error("Not authorized or comment not found");
  await query(
    `UPDATE community_posts SET comments_count = GREATEST(comments_count - $2, 0) WHERE id = $1`,
    [postId, deletedCount],
  );
  return { id: commentId, deleted_count: deletedCount };
};

// ─── My Posts ─────────────────────────────────────────────────────

const getMyPosts = async (userId, page = 1, limit = 20) => {
  const pageNum = parseInt(page) || 1;
  const limitNum = parseInt(limit) || 20;
  const offset = (pageNum - 1) * limitNum;

  const result = await query(
    `SELECT
      cp.id, cp.content, cp.category,
      cp.media_url, cp.media_type,
      cp.video_thumbnail, cp.video_duration, cp.is_processing,
      cp.likes_count, cp.comments_count,
      cp.created_at, cp.updated_at,
      ud.name     AS author_name,
      ud.pic_url  AS author_pic,
      true        AS is_my_post,
      EXISTS (
        SELECT 1 FROM post_likes pl
        WHERE pl.post_id = cp.id AND pl.user_id = $1::uuid
      ) AS is_liked_by_me
    FROM community_posts cp
    JOIN user_details ud ON ud.user_id = cp.user_id
    WHERE cp.user_id = $1::uuid
    ORDER BY cp.created_at DESC
    LIMIT $2 OFFSET $3`,
    [userId, limitNum, offset],
  );
  // ✅ normalize every row
  return result.rows.map(normalizePost);
};

// ─── Update Post ──────────────────────────────────────────────────

const updatePost = async (userId, postId, content) => {
  const result = await userSafety.transaction(async client => {
    await userSafety.requireCommunityParticipation(client, userId);
    return client.query(
      `UPDATE community_posts
     SET content = $1, updated_at = NOW()
     WHERE id = $2 AND user_id = $3::uuid
     RETURNING id, content, category, media_url, media_type,
               video_thumbnail, video_duration, is_processing,
               likes_count, comments_count, created_at, updated_at`,
      [content.trim(), postId, userId],
    );
  });
  if (result.rows.length === 0)
    throw new Error("Not authorized or post not found");
  return normalizePost(result.rows[0]);
};

const isMediaVisible = async (viewer, mediaUrl) => {
  if (!viewer || !media.publicPath.test(mediaUrl)) return false;
  const result = await query(
    `SELECT 1 FROM public.community_posts
     WHERE (media_url = $2 OR video_thumbnail = $2) AND is_processing IS NOT TRUE
       AND content_is_publicly_visible('community_post', id::text)
       AND NOT user_pair_blocked($1::uuid, user_id)
     LIMIT 1`,
    [viewer, mediaUrl],
  );
  return result.rowCount > 0;
};

module.exports = {
  getPosts,
  getMember,
  setMemberFollow,
  getMyPosts,
  createPost,
  updatePost,
  deletePost,
  toggleLike,
  getComments,
  addComment,
  deleteComment,
  isMediaVisible,
};
