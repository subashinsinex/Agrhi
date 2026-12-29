const express = require("express");
const router = express.Router();
const path = require("path");
const fs = require("fs");
const multer = require("multer");
const jwtChecker = require("../middleware/jwtChecker");
const { requireTerms } = require("../services/termsServices");
const { asyncLocalStorage } = require("../db/database");
const communityServices = require("../services/communityServices");

// ─── Multer Setup ─────────────────────────────────────────────────

const { randomUUID } = require("node:crypto");
const { stagingDir, cleanup } = require("../services/communityMedia");
const storage = multer.diskStorage({
  destination: stagingDir,
  filename(req, file, cb) {
    const name = randomUUID() + path.extname(file.originalname).toLowerCase();
    req.stagedMedia = path.join(stagingDir, name);
    cb(null, name);
  },
});

const upload = multer({
  storage,
  fileFilter(req, file, cb) {
    const ext = path.extname(file.originalname).toLowerCase().slice(1);
    const video = ["mp4", "mov", "avi", "mkv", "webm"].includes(ext);
    const format = ext === "jpg" ? "jpeg" : ext;
    const mime = file.mimetype.toLowerCase();
    if ((!video && !["jpeg", "png", "webp"].includes(format)) ||
        (mime !== "application/octet-stream" &&
          !(video ? mime.startsWith("video/") : mime.replace("image/jpg", "image/jpeg") === "image/" + format))) {
      return cb(Object.assign(new Error("Unsupported media type"), { status: 400 }));
    }
    file.format = video ? "video" : format;
    cb(null, true);
  },
  limits: { fileSize: 50 * 1024 * 1024, files: 1, fields: 8, parts: 10 },
}).single("media");

// ─── Feed ─────────────────────────────────────────────────────────

router.get("/getPosts", jwtChecker, async (req, res) => {
  res.set('Cache-Control', 'private, no-store');
  try {
    const { page, limit, category } = req.query;
    const posts = await communityServices.getPosts(
      req.user_id,
      page,
      limit,
      category,
    );
    res.json(posts);
  } catch (error) {
    console.error("Route getPosts error:", error);
    res.status(500).json({ message: "Error fetching posts" });
  }
});

function memberHandler(handler) {
  return async (req, res) => {
    res.set('Cache-Control', 'private, no-store');
    try {
      res.json(await handler(req));
    } catch (error) {
      if (error.status) return res.status(error.status).json({ message: error.message });
      console.error('Community member request failed', { code: error.code });
      res.status(500).json({ message: 'Community member unavailable. Please try again.' });
    }
  };
}

router.get('/posts/:postId/author', jwtChecker, memberHandler(req =>
  communityServices.getMember(req.user_id, req.params.postId, req.query.page)));
router.put('/posts/:postId/author/follow', jwtChecker, memberHandler(req =>
  communityServices.setMemberFollow(req.user_id, req.params.postId, true)));
router.delete('/posts/:postId/author/follow', jwtChecker, memberHandler(req =>
  communityServices.setMemberFollow(req.user_id, req.params.postId, false)));

// ─── Create Post ──────────────────────────────────────────────────

router.post(
  "/createPost",
  jwtChecker,
  requireTerms,
  (req, res) => upload(req, res, error =>
    asyncLocalStorage.run({ userId: req.user_id }, async () => {
      try {
        if (error) throw error;
        const { content, category } = req.body ?? {};
        if (typeof content !== "string" || !content.trim()) {
          return res.status(400).json({ message: "Content cannot be empty" });
        }
        const post = await communityServices.createPost(
          req.user_id, content.trim(), category, req.file,
        );
        res.status(201).json(post);
      } catch (failure) {
        if (failure instanceof multer.MulterError) {
          const status = failure.code === "LIMIT_FILE_SIZE" ? 413 : 400;
          return res.status(status).json({ message: "Invalid media upload" });
        }
        if (failure.status) return res.status(failure.status).json({ message: failure.message });
        console.error("Community post creation failed", { code: failure.code });
        res.status(500).json({ message: "Error creating post" });
      } finally {
        // Only the private input is owned by the request, never a published file.
        if (req.stagedMedia) await cleanup(req.stagedMedia);
      }
    }),
  ),
);

// ─── Delete Post ──────────────────────────────────────────────────

router.delete("/deletePost/:postId", jwtChecker, async (req, res) => {
  try {
    const result = await communityServices.deletePost(
      req.user_id,
      req.params.postId,
    );
    res.json(result);
  } catch (error) {
    console.error("Route deletePost error:", error);
    if (error.message === "Not authorized or post not found") {
      return res.status(403).json({ message: error.message });
    }
    res.status(500).json({ message: "Error deleting post" });
  }
});

// ─── Toggle Like ──────────────────────────────────────────────────

router.post("/toggleLike/:postId", jwtChecker, async (req, res) => {
  try {
    const result = await communityServices.toggleLike(
      req.user_id,
      req.params.postId,
    );
    res.json(result);
  } catch (error) {
    if (error.status) return res.status(error.status).json({ message: error.message });
    console.error("Route toggleLike error:", error);
    if (error.message === "Post not found") return res.status(404).json({ message: error.message });
    res.status(500).json({ message: "Error toggling like" });
  }
});

// ─── Get Comments ─────────────────────────────────────────────────

router.get("/getComments/:postId", jwtChecker, async (req, res) => {
  res.set('Cache-Control', 'private, no-store');
  try {
    const comments = await communityServices.getComments(
      req.user_id,
      req.params.postId,
    );
    res.json(comments);
  } catch (error) {
    if (error.status) return res.status(error.status).json({ message: error.message });
    console.error("Route getComments error:", error);
    res.status(500).json({ message: "Error fetching comments" });
  }
});

// ─── Add Comment ──────────────────────────────────────────────────

router.post("/addComment/:postId", jwtChecker, requireTerms, async (req, res) => {
  try {
    const { content, parent_comment_id } = req.body;
    if (!content || content.trim() === "") {
      return res.status(400).json({ message: "Comment cannot be empty" });
    }
    const comment = await communityServices.addComment(
      req.user_id,
      req.params.postId,
      content.trim(),
      parent_comment_id ?? null,
    );
    res.status(201).json(comment);
  } catch (error) {
    if (error.status) return res.status(error.status).json({ message: error.message });
    console.error("Route addComment error:", error);
    if (error.message === "Post not found" || error.message === "Parent comment not found") {
      return res.status(404).json({ message: error.message });
    }
    res.status(500).json({ message: "Error adding comment" });
  }
});

// ─── Delete Comment ───────────────────────────────────────────────

router.delete(
  "/deleteComment/:postId/:commentId",
  jwtChecker,
  async (req, res) => {
    try {
      const result = await communityServices.deleteComment(
        req.user_id,
        req.params.postId,
        req.params.commentId,
      );
      res.json(result);
    } catch (error) {
      console.error("Route deleteComment error:", error);
      if (error.message === "Not authorized or comment not found") {
        return res.status(403).json({ message: error.message });
      }
      res.status(500).json({ message: "Error deleting comment" });
    }
  },
);

// ─── Stream Video ─────────────────────────────────────────────────

router.get("/stream/:filename", jwtChecker, (req, res) => {
  res.set("Cache-Control", "private, no-store");
  const { filename } = req.params;

  if (!/^[\w\-]+\.mp4$/.test(filename)) {
    return res.status(400).json({ message: "Invalid filename" });
  }

  communityServices.isMediaVisible(req.user_id, `/uploads/community/videos/compressed/${filename}`)
    .then((visible) => {
      if (!visible) return res.sendStatus(404);
      streamVideo(req, res, filename);
    })
    .catch(() => res.sendStatus(404));
});

function streamVideo(req, res, filename) {
  const videoPath = path.join(
    __dirname,
    "../uploads/community/videos/compressed",
    filename,
  );

  if (!fs.existsSync(videoPath)) {
    return res.status(202).json({ message: "Video is still processing" });
  }

  const fileSize = fs.statSync(videoPath).size;
  const range = req.headers.range;

  res.setHeader("Access-Control-Allow-Origin", "*");
  res.setHeader("Accept-Ranges", "bytes");
  res.setHeader("Content-Type", "video/mp4");

  if (!range) {
    res.writeHead(200, { "Content-Length": fileSize });
    fs.createReadStream(videoPath).pipe(res);
    return;
  }

  const [startStr, endStr] = range.replace(/bytes=/, "").split("-");
  const start = parseInt(startStr, 10);
  const end = endStr ? parseInt(endStr, 10) : fileSize - 1;

  res.writeHead(206, {
    "Content-Range": `bytes ${start}-${end}/${fileSize}`,
    "Content-Length": end - start + 1,
  });

  fs.createReadStream(videoPath, { start, end }).pipe(res);
}

// ─── My Posts ─────────────────────────────────────────────────────

router.get("/getMyPosts", jwtChecker, async (req, res) => {
  try {
    const { page, limit } = req.query;
    const posts = await communityServices.getMyPosts(req.user_id, page, limit);
    res.json(posts);
  } catch (error) {
    console.error("Route getMyPosts error:", error);
    res.status(500).json({ message: "Error fetching my posts" });
  }
});

// ─── Update Post ──────────────────────────────────────────────────

router.put("/updatePost/:postId", jwtChecker, requireTerms, async (req, res) => {
  try {
    const { content } = req.body;
    if (!content || content.trim() === "") {
      return res.status(400).json({ message: "Content cannot be empty" });
    }
    const post = await communityServices.updatePost(
      req.user_id,
      req.params.postId,
      content.trim(),
    );
    res.json(post);
  } catch (error) {
    console.error("Route updatePost error:", error);
    if (error.status) return res.status(error.status).json({ message: error.message });
    if (error.message === "Not authorized or post not found") {
      return res.status(403).json({ message: error.message });
    }
    res.status(500).json({ message: "Error updating post" });
  }
});

module.exports = router;
