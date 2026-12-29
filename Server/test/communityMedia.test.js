const { test, before, after, afterEach } = require("node:test");
const assert = require("node:assert/strict");
const { AsyncLocalStorage } = require("node:async_hooks");
const { execFileSync } = require("node:child_process");
const fs = require("node:fs/promises");
const path = require("node:path");
const os = require("node:os");
const express = require("express");
const sharp = require("sharp");
const { optimizeCommunityImage, maxImageBytes } = require("../utils/imageCompressor");

let root, media, service, server, url, failure, videoDone;
const posts = new Map();
let serial = 0;
const owner = "00000000-0000-4000-8000-000000000001";
const disk = name => path.join(root, name.slice("/uploads/".length));
const delay = ms => new Promise(resolve => setTimeout(resolve, ms));

// Run the actual safety transaction, with faults at individual SQL boundaries.
const basePool = {
  async connect() {
    let pending;
    return {
      release() {},
      async query(sql, parameters) {
        if (sql.includes("user_safety_restricted")) return { rows: [{ restricted: failure === "restricted" }] };
        if (sql.includes("INSERT INTO community_posts")) {
          if (failure === "insert") throw new Error("insert failed");
          const [user_id, content, category, media_url, media_type, is_processing] = parameters;
          pending = { id: ++serial, user_id, content, category, media_url, media_type, is_processing };
          return { rows: [pending] };
        }
        if (sql.startsWith("COMMIT") && pending) {
          if (failure !== "rollback") posts.set(pending.id, pending);
          if (["rollback", "lost", "unknown"].includes(failure)) throw new Error("commit reply lost");
        }
        if (sql.startsWith("SELECT 1 FROM community_posts WHERE id=")) {
          if (failure === "unknown") throw new Error("DB offline");
          const [id, user, ref] = parameters;
          return { rowCount: Number(posts.get(id)?.media_url === ref && user === owner) };
        }
        if (sql.includes("SET content")) {
          if (failure === "edit") throw new Error("write failed");
          pending = { ...posts.get(Number(parameters[1])), content: parameters[0] };
          return { rows: [pending] };
        }
        return { rows: [] };
      },
    };
  },
  async query(sql, args) {
    if (sql.includes("ugc_terms_versions")) return { rows: [{ version: "test", accepted_at: null }] };
    if (sql.includes("content_is_publicly_visible")) {
      assert.match(sql, /NOT user_pair_blocked/);
      return { rowCount: Number(args[0] === owner && [...posts.values()].some(p => p.media_url === args[1])) };
    }
    if (sql.includes("lower(media_url)")) {
      return { rowCount: Number([...posts.values()].some(p => [p.media_url, p.video_thumbnail].includes(args[0]))) };
    }
    if (sql.includes("video_duration=$3")) {
      const [media_url, video_thumbnail, video_duration, id] = args;
      Object.assign(posts.get(id), { media_url, video_thumbnail, video_duration, is_processing: false });
      videoDone = true;
      return { rowCount: 1 };
    }
    if (sql.includes("DELETE FROM community_posts")) {
      const id = Number(args[0]);
      const row = posts.get(id);
      posts.delete(id);
      return { rows: [row] };
    }
    throw new Error("Unexpected query: " + sql);
  },
};

function stub(name, exports) {
  require.cache[require.resolve(name)] = { loaded: true, exports };
}

before(async () => {
  delete process.env.AGRHI_DELETION_SECRET;
  delete process.env.AGRHI_UGC_TERMS_VERSION;
  root = await fs.mkdtemp(path.join(os.tmpdir(), "agrhi-community-"));
  stub("../db/database", { basePool, query: basePool.query, asyncLocalStorage: new AsyncLocalStorage() });
  stub("../middleware/jwtChecker", (req, res, next) => { req.user_id = owner; next(); });
  const join = path.join;
  try {
    path.join = (...parts) => parts.at(-1) === "uploads" ? root : join(...parts);
    media = require("../services/communityMedia");
  } finally { path.join = join; }
  service = require("../services/communityServices");
  const app = express();
  app.use(express.json(), require("../routes/communityRoutes"));
  server = app.listen(0, "127.0.0.1");
  await new Promise(resolve => server.once("listening", resolve));
  url = "http://127.0.0.1:" + server.address().port;
});

afterEach(async () => {
  failure = null;
  delete process.env.AGRHI_UGC_TERMS_VERSION;
  for (let i = 0; i < 20 && (await fs.readdir(media.stagingDir)).length; i++) await delay(10);
  assert.deepEqual(await fs.readdir(media.stagingDir), []);
  const expected = [...posts.values()].flatMap(p => [p.media_url, p.video_thumbnail])
    .filter(Boolean).map(ref => path.relative(media.root, disk(ref))).sort();
  const actual = (await fs.readdir(media.root, { recursive: true, withFileTypes: true }))
    .filter(f => f.isFile()).map(f => path.relative(media.root, path.join(f.parentPath, f.name))).sort();
  assert.deepEqual(actual, expected);
});

after(async () => {
  server?.close();
  if (root) await fs.rm(root, { recursive: true, force: true });
});

async function upload(bytes, name = "post.jpg", content = "harvest") {
  const form = new FormData();
  form.append("content", content);
  if (bytes) form.append("media", new Blob([bytes]), name);
  const response = await fetch(url + "/createPost", { method: "POST", body: form });
  return { status: response.status, ...await response.json() };
}

const fixture = (width = 360, height = 240) => sharp({
  create: { width, height, channels: 4, background: { r: 20, g: 150, b: 40, alpha: 0.5 } },
});

for (const format of ["jpeg", "png", "webp"]) {
  test("optimized " + format + " is validated and preserved byte-for-byte", async () => {
    const bytes = await fixture()[format]().toBuffer();
    const result = await upload(bytes, "crop." + format);
    assert.equal(result.status, 201);
    assert.equal(result.media_type, "image");
    assert.deepEqual(await fs.readFile(disk(result.media_url)), bytes);
  });
}

test("large photos rotate, scale inside 1920 and lose EXIF", async () => {
  const photo = await fixture(4000, 3000).withMetadata({ orientation: 6 }).jpeg().toBuffer();
  const result = await upload(photo);
  const meta = await sharp(await fs.readFile(disk(result.media_url))).metadata();
  assert.deepEqual([meta.width, meta.height, meta.format], [1440, 1920, "webp"]);
  assert.equal(meta.exif, undefined);
  assert.equal(meta.orientation, undefined);
});

test("transparent PNG keeps its alpha after resizing", async () => {
  const result = await upload(await fixture(2560, 1280).png().toBuffer(), "crop.png");
  const image = sharp(await fs.readFile(disk(result.media_url)));
  assert.equal((await image.metadata()).width, 1920);
  assert.ok(Math.abs((await image.raw().toBuffer())[3] - 128) <= 1);
});

test("bad content, misleading extensions, extreme dimensions and sizes are rejected", async () => {
  const png = await fixture().png().toBuffer();
  for (const [bytes, name] of [[png, "fake.jpg"], [png, "fake.mp4"], [png, "bad.jpg.exe"],
    [png.subarray(0, 90), "truncated.png"], ["bad", "post.jpg"],
    [await fixture(12001, 2).png().toBuffer(), "wide.png"]]) {
    assert.equal((await upload(bytes, name)).status, 400, name);
  }
  assert.equal((await upload(Buffer.alloc(maxImageBytes + 1))).status, 413);
  assert.equal((await upload(png, "image.png", " ")).status, 400);
});

test("terms and participation gates still reject uploads", async () => {
  process.env.AGRHI_UGC_TERMS_VERSION = "test";
  const bytes = await fixture().jpeg().toBuffer();
  assert.equal((await upload(bytes)).status, 428);
  delete process.env.AGRHI_UGC_TERMS_VERSION;
  failure = "restricted";
  assert.equal((await upload(bytes)).status, 403);
});

test("insert failure, rollback, lost reply and unreachable reconciliation", async () => {
  const bytes = await fixture().jpeg().toBuffer();
  for (failure of ["insert", "rollback", "lost", "unknown"]) {
    const result = await upload(bytes);
    assert.equal(result.status, failure === "lost" ? 201 : 500);
  }
});

test("text edits preserve the image, including on database failure", async () => {
  const bytes = await fixture().jpeg().toBuffer();
  const post = await upload(bytes);
  const edit = () => fetch(url + "/updatePost/" + post.id, {
    method: "PUT", headers: { "content-type": "application/json" }, body: '{"content":"updated"}',
  });
  failure = "edit";
  assert.equal((await edit()).status, 500);
  assert.deepEqual(await fs.readFile(disk(post.media_url)), bytes);
  failure = null;
  assert.equal((await (await edit()).json()).media_url, post.media_url);
  assert.equal(await service.isMediaVisible(owner, post.media_url), true);
  assert.equal(await service.isMediaVisible("blocked", post.media_url), false);
  assert.equal(await service.isMediaVisible(owner, "/uploads/community/videos/raw/i.mp4"), false);
  assert.equal(await service.isMediaVisible(owner, post.media_url + ".tmp"), false);
  await service.deletePost(owner, post.id);
  await assert.rejects(fs.access(disk(post.media_url)), { code: "ENOENT" });
});

test("concurrent uploads have independent stored files and bounded work", async t => {
  const bytes = await fixture(2100, 400).jpeg().toBuffer();
  let peak = 0, active = 0;
  const read = fs.readFile;
  t.mock.method(fs, "readFile", async (...args) => {
    peak = Math.max(peak, ++active);
    try { await delay(15); return await read(...args); }
    finally { active--; }
  });
  const results = await Promise.all(Array.from({ length: 6 }, () => upload(bytes)));
  assert.ok(results.every(r => r.status === 201));
  assert.equal(new Set(results.map(r => r.media_url)).size, 6);
  assert.equal(peak, 2);
});

test("a full image queue rejects excess work without decoding it", async () => {
  const bytes = await fixture().jpeg().toBuffer();
  const file = { path: path.join(root, "queue.jpg"), format: "jpeg", size: bytes.length };
  await fs.writeFile(file.path, bytes);
  const jobs = Array.from({ length: 11 }, () => optimizeCommunityImage(file));
  await assert.rejects(jobs.pop(), { status: 503 });
  assert.deepEqual(await Promise.all(jobs), Array(10).fill("jpg"));
});

test("compression write failure removes partial output and the private original", async t => {
  const rename = fs.rename;
  t.mock.method(fs, "rename", async (from, to) => {
    if (from.endsWith(".tmp")) throw Object.assign(new Error("disk full"), { code: "ENOSPC" });
    return rename(from, to);
  });
  assert.equal((await upload(await fixture(2400, 600).jpeg().toBuffer())).status, 500);
});

test("video still runs through FFprobe, thumbnail generation and publication", async () => {
  const movie = path.join(root, "test.mp4");
  execFileSync(require("ffmpeg-static"), ["-loglevel", "error", "-f", "lavfi", "-i",
    "color=c=green:s=320x240:d=2", "-an", "-c:v", "libx264", movie], { windowsHide: true });
  const post = await upload(await fs.readFile(movie), "test.mp4");
  assert.equal(post.media_type, "video");
  assert.equal(post.is_processing, true);
  for (let i = 0; i < 100 && !videoDone; i++) await delay(100);
  assert.equal(posts.get(post.id).video_duration, 2);
  assert.ok((await fs.stat(disk(posts.get(post.id).video_thumbnail))).size > 0);
});
