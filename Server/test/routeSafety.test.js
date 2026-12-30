const { test, before, after } = require("node:test");
const assert = require("node:assert/strict");
const fs = require("node:fs/promises");
const os = require("node:os");
const path = require("node:path");
const express = require("express");
const { createRateLimit } = require("../utils/rateLimit");

let root, server, url;
let userId = "chat-user";
let checked = 0, replies = 0;

// Exercise the real routers without opening an application database.
function stub(name, exports) {
  require.cache[require.resolve(name)] = { loaded: true, exports };
}

before(async () => {
  root = await fs.mkdtemp(path.join(os.tmpdir(), "agrhi-routes-"));
  await fs.mkdir(path.join(root, "videos/compressed"), { recursive: true });
  await fs.writeFile(path.join(root, "videos/compressed/clip.mp4"), Buffer.alloc(5000, 7));
  stub("../db/database", {});
  stub("../utils/logger", { info() {}, warn() {}, error() {} });
  stub("../middleware/jwtChecker", (req, _res, next) => { req.user_id = userId; next(); });
  stub("../services/termsServices", { requireTerms: (_req, _res, next) => next() });
  stub("../services/communityMedia", { root, stagingDir: root, async cleanup() {} });
  stub("../services/communityServices", { isMediaVisible: async () => true });
  stub("../services/aiChatServices", { chat: async () => { replies++; return { reply: "ok" }; } });
  stub("../services/loginServices", {
    async login(_phone, password) {
      checked++;
      return password === "right"
        ? { success: true, access_token: "a", refresh_token: "r" }
        : { success: false, message: "Invalid phone number or password" };
    },
  });
  const app = express();
  app.use(express.json());
  app.use("/community", require("../routes/communityRoutes"));
  app.use("/chatbot", require("../routes/aiChatRoutes"));
  app.use(require("../routes/loginRoutes"));
  server = await new Promise(resolve => { const s = app.listen(0, "127.0.0.1", () => resolve(s)); });
  url = `http://127.0.0.1:${server.address().port}`;
});

after(async () => {
  server.closeAllConnections();
  await new Promise(resolve => server.close(resolve));
  await fs.rm(root, { recursive: true, force: true });
});

const clip = (range, name = "clip.mp4") =>
  fetch(`${url}/community/stream/${name}`, { headers: range ? { Range: range } : {} });
const post = (route, body) => fetch(url + route, {
  method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify(body),
});
const signIn = (phone_number, password) => post("/login", { phone_number, password, platform: "app" });

test("video ranges never crash the server", async () => {
  for (const [range, status, contentRange, length] of [
    [null, 200, null, 5000],
    ["bytes=0-99", 206, "bytes 0-99/5000", 100],
    ["bytes=4900-", 206, "bytes 4900-4999/5000", 100],
    ["bytes=-500", 206, "bytes 4500-4999/5000", 500],
    ["bytes=0-999999", 206, "bytes 0-4999/5000", 5000],
    ["bytes=99999-", 416, "bytes */5000"],
    ["bytes=abc", 416, "bytes */5000"],
  ]) {
    const response = await clip(range);
    const body = await response.arrayBuffer();
    assert.equal(response.status, status, String(range));
    assert.equal(response.headers.get("content-range"), contentRange, String(range));
    if (length) {
      assert.equal(body.byteLength, length, String(range));
      assert.equal(response.headers.get("content-type"), "video/mp4");
      assert.equal(response.headers.get("cache-control"), "private, no-store");
    }
  }
  assert.equal((await clip(null, "pending.mp4")).status, 202);
});

test("sign-in attempts are limited per phone number, including parallel guesses", async () => {
  const phone = "9000000001";
  const statuses = (await Promise.all(Array.from({ length: 25 }, () => signIn(phone, "wrong")))).map(r => r.status);
  assert.equal(statuses.filter(s => s === 401).length, 10);
  assert.equal(statuses.filter(s => s === 429).length, 15);
  assert.equal(checked, 10);
  // Spellings that a numeric column treats as the same number share the limit.
  for (const same of [9000000001, " 9000000001 ", "+9000000001", "0009000000001"]) {
    const blocked = await signIn(same, "right");
    assert.equal(blocked.status, 429, String(same));
    assert.ok(Number(blocked.headers.get("retry-after")) > 0);
  }
  assert.equal((await signIn("9000000002", "right")).status, 200);
});

test("a successful sign-in resets the limit and malformed input is rejected", async () => {
  for (let round = 0; round < 2; round++) {
    for (let i = 0; i < 9; i++) assert.equal((await signIn("9000000003", "wrong")).status, 401);
    assert.equal((await signIn("9000000003", "right")).status, 200);
  }
  const before = checked;
  for (const phone of ["0x218711A01", "9_000_000_004", "", null, {}]) {
    assert.equal((await signIn(phone, "right")).status, 401);
  }
  assert.equal((await signIn("9000000004", { $ne: "" })).status, 401);
  assert.equal(checked, before);
});

test("chat limits message length and messages per account", async () => {
  assert.equal((await post("/chatbot/chat/s", { message: "x".repeat(8001) })).status, 400);
  assert.equal(replies, 0);
  for (let i = 0; i < 30; i++) assert.equal((await post("/chatbot/chat/s", { message: "hi" })).status, 200);
  const blocked = await post("/chatbot/chat/other-session", { message: "hi" });
  assert.equal(blocked.status, 429);
  assert.ok(Number(blocked.headers.get("retry-after")) > 0);
  assert.equal(replies, 30);
  userId = "another-user";
  assert.equal((await post("/chatbot/chat/s", { message: "hi" })).status, 200);
});

test("limits expire and stored keys stay bounded", t => {
  t.mock.timers.enable({ apis: ["Date"], now: 1_000_000 });
  const limiter = createRateLimit({ limit: 1, windowMs: 1000, maxKeys: 2 });
  assert.equal(limiter.take("a"), 0);
  assert.equal(limiter.take("a"), 1);
  t.mock.timers.tick(1000);
  assert.equal(limiter.take("a"), 0);
  limiter.take("b");
  limiter.take("c");
  assert.equal(limiter.take("c"), 1);
  assert.equal(limiter.take("a"), 0, "the oldest key makes room");
});
