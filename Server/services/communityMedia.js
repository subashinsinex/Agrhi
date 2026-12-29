const fs = require("node:fs/promises");
const path = require("node:path");
const { basePool } = require("../db/database");
const { optimizeCommunityImage } = require("../utils/imageCompressor");
const logger = require("../utils/logger");

const uploadRoot = path.join(__dirname, "..", "uploads");
const stagingDir = path.join(uploadRoot, "community_staging");
const root = path.join(uploadRoot, "community");
const prefix = "/uploads/community/";
const publicPath = /^\/uploads\/community\/(?:(?:images|thumbnails)\/[\w.-]+\.(?:jpe?g|png|webp)|videos\/compressed\/[\w-]+\.mp4)$/i;

async function cleanup(file) {
  try { await fs.unlink(file); }
  catch (error) {
    if (error.code !== "ENOENT") logger.warn("Community media cleanup failed", { code: error.code });
  }
}

async function removeRetired(url) {
  if (!url || (!publicPath.test(url) &&
      !/^\/uploads\/community\/videos\/raw\/[\w-]+\.(?:mp4|mov|avi|mkv|webm)$/i.test(url))) return;
  try {
    const used = await basePool.query(
      "SELECT 1 FROM community_posts WHERE lower(media_url)=lower($1) OR lower(video_thumbnail)=lower($1) LIMIT 1",
      [url],
    );
    if (!used.rowCount) await cleanup(path.join(root, url.slice(prefix.length)));
  } catch {
    logger.warn("Unable to confirm retired Community media references");
  }
}

// An image renamed to a movie must not bypass Sharp and reach the video worker.
async function checkVideo(file) {
  const handle = await fs.open(file.path, "r");
  try {
    const header = Buffer.alloc(12);
    await handle.read(header, 0, header.length, 0);
    const type = header.toString("latin1", 4, 8);
    if (["ftyp", "moov", "mdat", "wide", "free"].includes(type) ||
        (header.toString("ascii", 0, 4) === "RIFF" && header.toString("ascii", 8) === "AVI ") ||
        header.readUInt32BE() === 0x1a45dfa3) return;
    throw Object.assign(new Error("Invalid video file"), { status: 400 });
  } finally {
    await handle.close();
  }
}

async function prepare(file) {
  if (file.format === "video") {
    await checkVideo(file);
    return { type: "video", relative: "videos/raw/" + file.filename };
  }
  const extension = await optimizeCommunityImage(file);
  return { type: "image", relative: "images/" + path.parse(file.filename).name + "." + extension };
}

module.exports = { root, prefix, publicPath, stagingDir, cleanup, removeRetired, prepare };
