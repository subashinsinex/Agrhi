const path = require("path");
const fs = require("fs");
const ffmpeg = require("fluent-ffmpeg");
const ffmpegPath = require("ffmpeg-static");
const ffprobePath = require("ffprobe-static").path;
const { query, basePool } = require("../db/database");
const moderationServices = require("./moderationServices");
const userSafety = require("./userSafetyServices");

ffmpeg.setFfmpegPath(ffmpegPath);
ffmpeg.setFfprobePath(ffprobePath);

// ─── Ensure Upload Folders ────────────────────────────────────────

const DIRS = [
  "uploads/community/images",
  "uploads/community/videos/raw",
  "uploads/community/videos/compressed",
  "uploads/community/thumbnails",
];
DIRS.forEach((dir) => {
  if (!fs.existsSync(dir)) fs.mkdirSync(dir, { recursive: true });
});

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

const moveToCompressed = (inputPath, outputFilename) => {
  return new Promise((resolve, reject) => {
    const outputPath = `uploads/community/videos/compressed/${outputFilename}`;
    try {
      fs.renameSync(inputPath, outputPath);
      resolve(outputPath);
    } catch (err) {
      try {
        fs.copyFileSync(inputPath, outputPath);
        fs.unlinkSync(inputPath);
        resolve(outputPath);
      } catch (copyErr) {
        reject(copyErr);
      }
    }
  });
};

const generateThumbnail = (videoPath, thumbFilename) => {
  return new Promise((resolve, reject) => {
    ffmpeg(videoPath)
      .screenshots({
        timestamps: ["00:00:01"],
        filename: thumbFilename,
        folder: "uploads/community/thumbnails",
        size: "480x?",
      })
      .on("end", () => resolve(`uploads/community/thumbnails/${thumbFilename}`))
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
    const baseName = path.basename(file.path, path.extname(file.path));
    const compressedFilename = `compressed_${baseName}.mp4`;
    const thumbFilename = `thumb_${Date.now()}.jpg`;

    const compressedPath = await moveToCompressed(
      file.path,
      compressedFilename,
    );

    const [, duration] = await Promise.all([
      generateThumbnail(compressedPath, thumbFilename),
      getVideoDuration(compressedPath),
    ]);

    if (duration > 35) {
      fs.unlinkSync(compressedPath);
      throw new Error("Video exceeds 30 second limit");
    }

    await query(
      `UPDATE community_posts
       SET media_url       = $1,
           video_thumbnail = $2,
           video_duration  = $3,
           is_processing   = false
       WHERE id = $4`,
      [
        `/${compressedPath}`,
        `/uploads/community/thumbnails/${thumbFilename}`,
        duration,
        postId,
      ],
    );

    console.log(`✅ Video processed for post ${postId} (${duration}s)`);
  } catch (err) {
    console.error(`❌ Video processing failed for post ${postId}:`, err);
    await query(
      `UPDATE community_posts
       SET is_processing = false, media_url = NULL, media_type = 'none'
       WHERE id = $1`,
      [postId],
    ).catch(() => {});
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
      COALESCE(ud.name, 'Deleted account') AS author_name,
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

  const result = await query(baseQuery, params);
  // ✅ normalize every row so Flutter always gets correct bool/int types
  return result.rows.map(normalizePost);
};

const createPost = async (userId, content, category, file) => {
  const isVideo = file?.mimetype.startsWith("video/");

  const mediaType = file ? (isVideo ? "video" : "image") : "none";
  const mediaUrl = file
    ? isVideo
      ? `/uploads/community/videos/raw/${file.filename}`
      : `/uploads/community/images/${file.filename}`
    : null;

  const result = await userSafety.transaction(async client => {
    await userSafety.requireCommunityParticipation(client, userId);
    return client.query(
    `INSERT INTO community_posts
      (user_id, content, category, media_url, media_type,
       video_thumbnail, video_duration, is_processing)
     VALUES ($1::uuid, $2, $3, $4, $5, NULL, NULL, $6)
     RETURNING *`,
      [userId, content, category || "general", mediaUrl, mediaType, !!isVideo],
    );
  });

  const post = result.rows[0];

  if (isVideo) {
    _processVideoInBackground(post.id, file, userId).catch((err) =>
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
  [media_url, video_thumbnail].forEach((filePath) => {
    if (!filePath) return;
    const abs = path.join(__dirname, "..", filePath);
    try {
      if (fs.existsSync(abs)) fs.unlinkSync(abs);
    } catch (_) {}
  });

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

const isMediaVisible = async (mediaUrl) => {
  return moderationServices.isCommunityMediaVisible(mediaUrl);
};

module.exports = {
  getPosts,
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
