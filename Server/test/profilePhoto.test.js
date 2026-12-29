const { test, before, after, beforeEach, afterEach } = require("node:test");
const assert = require("node:assert/strict");
const fs = require("node:fs/promises");
const path = require("node:path");
const os = require("node:os");
const express = require("express");
const sharp = require("sharp");

const old = "/uploads/profile_images/old.jpg";
let root, photos, staging, server, address, png, current, failure, shared;
const local = url => path.join(photos, path.basename(url));

// Emulate row locking and faults without opening an application database.
let lock = Promise.resolve();
const basePool = {
  async query(sql, [url]) {
    if (sql.includes("FOR UPDATE")) return lock;
    assert.match(sql, /lower\(pic_url\)/);
    return { rowCount: Number(url === current || url === shared) };
  },
  async connect() {
    let unlock, pending;
    return {
      async query(sql, values) {
        if (sql === "BEGIN") return;
        if (sql.startsWith("SELECT pic_url")) {
          assert.match(sql, /FOR UPDATE/);
          const previous = lock;
          lock = new Promise(resolve => { unlock = resolve; });
          await previous;
          return { rows: [{ pic_url: current }] };
        }
        if (sql.startsWith("UPDATE user_details")) {
          pending = values[0];
          await fs.access(local(current));
          if (pending !== "no-image") await fs.access(local(pending));
          if (failure === "update") throw new Error("write failed");
          return { rowCount: 1 };
        }
        if (sql === "COMMIT") {
          await fs.access(local(current));
          if (failure === "commit") throw new Error("commit rejected");
          current = pending;
          unlock();
          if (failure === "disconnect") throw new Error("reply lost");
          return;
        }
        assert.equal(sql, "ROLLBACK");
        unlock?.();
      },
      release() {},
    };
  },
};

function stub(name, exports) {
  require.cache[require.resolve(name)] = { loaded: true, exports };
}

before(async () => {
  root = await fs.mkdtemp(path.join(os.tmpdir(), "agrhi-photo-"));
  photos = path.join(root, "profile_images");
  staging = path.join(root, "profile_staging");
  await fs.mkdir(photos);
  stub("../db/database", { basePool });
  stub("../utils/logger", { info() {}, error() {}, warn() {} });
  stub("../services/forgotPasswordService", {});
  stub("../middleware/jwtChecker", (req, _res, next) => { req.user_id = "owner"; next(); });

  // Redirect the two module-level paths only during initialization.
  const join = path.join;
  const app = express();
  try {
    path.join = (...parts) => parts.at(-2) === "uploads" && parts.at(-1).startsWith("profile_")
      ? join(root, parts.at(-1)) : join(...parts);
    app.use(require("../routes/profileRoutes"));
  } finally {
    path.join = join;
  }
  server = app.listen(0, "127.0.0.1");
  await new Promise(resolve => server.once("listening", resolve));
  address = "http://127.0.0.1:" + server.address().port;
  png = await sharp({ create: { width: 800, height: 400, channels: 3, background: "green" } }).png().toBuffer();
});

beforeEach(async () => {
  current = old;
  failure = shared = null;
  await fs.writeFile(local(old), "original");
});

afterEach(async () => {
  assert.deepEqual(await fs.readdir(staging), []);
  const expected = new Set([current, shared].filter(url => url && url !== "no-image").map(url => path.basename(url)));
  assert.deepEqual(new Set(await fs.readdir(photos)), expected);
  if (expected.has("old.jpg")) assert.equal(await fs.readFile(local(old), "utf8"), "original");
  for (const name of expected) await fs.unlink(path.join(photos, name));
});

after(async () => {
  server?.close();
  if (root) await fs.rm(root, { recursive: true, force: true });
});

async function upload(bytes = png, count = 1) {
  const body = new FormData();
  for (let i = 0; i < count; i++) body.append("image", new Blob([bytes]), "camera.png");
  const res = await fetch(address + "/upload-photo", { method: "POST", body });
  return { status: res.status, ...await res.json() };
}

test("multipart replacement publishes only the compressed JPEG", async () => {
  const result = await upload();
  assert.equal(result.status, 200);
  assert.equal(result.pic_url, current);
  assert.match(current, /^\/uploads\/profile_images\/[a-f0-9-]+\.jpg$/);
  const image = await sharp(local(current)).metadata();
  assert.deepEqual([image.format, image.width, image.height], ["jpeg", 512, 256]);
});

test("the shared compressor still accepts a listing file path", async () => {
  const { compressImageInPlace } = require("../utils/imageCompressor");
  const file = path.join(staging, "listing.jpg");
  await fs.writeFile(file, png);
  await compressImageInPlace(file);
  const image = await sharp(await fs.readFile(file)).metadata();
  assert.deepEqual([image.format, image.width], ["jpeg", 800]);
  await fs.unlink(file);
});

test("corrupt input and duplicate parts leave the original intact", async () => {
  assert.equal((await upload("invalid")).status, 400);
  assert.equal((await upload(png, 2)).status, 400);
  assert.equal(current, old);
});

test("a truncated PNG passes metadata validation but fails decoding safely", async () => {
  const truncated = png.subarray(0, 100);
  assert.equal((await sharp(truncated).metadata()).format, "png");
  const result = await upload(truncated);
  assert.equal(result.success, false);
  assert.equal(current, old);
});

for (const stage of ["compression", "publish"]) {
  test(stage + " rename failure cleans up the upload and temporary JPEG", async t => {
    const rename = fs.rename;
    t.mock.method(fs, "rename", async (from, to) => {
      if (from.endsWith(".tmp") === (stage === "compression")) throw new Error("disk failure");
      return rename(from, to);
    });
    assert.equal((await upload()).status, 500);
    assert.equal(current, old);
  });
}

for (const stage of ["update", "commit", "disconnect"]) {
  test("database failure during " + stage + " preserves the referenced photo", async () => {
    failure = stage;
    assert.equal((await upload()).status, 500);
    assert.equal(current === old, stage !== "disconnect");
  });
}

test("concurrent replacements retire the preceding committed photo", async () => {
  const webp = await sharp(png).webp().toBuffer();
  const jpeg = await sharp(png).jpeg().toBuffer();
  const results = await Promise.all([upload(), upload(webp), upload(jpeg)]);
  assert.ok(results.every(result => result.success));
  assert.equal(new Set(results.map(result => result.pic_url)).size, 3);
  assert.ok(results.some(result => result.pic_url === current));
});

test("a photo shared with another profile survives replacement", async () => {
  shared = old;
  assert.equal((await upload()).status, 200);
  assert.notEqual(current, old);
});

test("removal keeps the old file until the database succeeds", async () => {
  const remove = () => fetch(address + "/remove-profile-picture/owner", { method: "DELETE" });
  failure = "update";
  assert.equal((await remove()).status, 500);
  assert.equal(current, old);
  assert.equal(await fs.readFile(local(old), "utf8"), "original");
  failure = null;
  assert.equal((await remove()).status, 200);
  assert.equal(current, "no-image");
});
