const { test } = require("node:test");
const assert = require("node:assert/strict");
const fs = require("node:fs");
const os = require("node:os");
const path = require("node:path");

test("requests are written to the text log without identifiers", t => {
  // The logger writes beside its own folder, so load a copy outside the project.
  const root = fs.mkdtempSync(path.join(os.tmpdir(), "agrhi-logger-"));
  t.after(() => fs.rmSync(root, { recursive: true, force: true }));
  fs.mkdirSync(path.join(root, "utils"));
  fs.copyFileSync(path.join(__dirname, "../utils/logger.js"), path.join(root, "utils/logger.js"));
  t.mock.method(console, "log", () => {});
  const logger = require(path.join(root, "utils/logger.js"));
  logger.http({ method: "GET", endpoint: "/getPosts", authenticated: true, hasIp: true,
    user_id: "user-1", ip: "203.0.113.5", status_code: 200, duration_ms: 7 });

  const files = fs.readdirSync(path.join(root, "logs"));
  assert.equal(files.length, 1);
  assert.match(files[0], /^app-\d{4}-\d{2}-\d{2}\.log$/);
  assert.match(fs.readFileSync(path.join(root, "logs", files[0]), "utf8"),
    /HTTP: GET \/getPosts \| user=authenticated \| ip=redacted \| status=200 \| duration=7ms\n$/);
});
