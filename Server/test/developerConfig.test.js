const { test } = require("node:test");
const assert = require("node:assert/strict");

// Exercise the real router and release policy without opening a database connection.
function stub(path, exports) {
  require.cache[require.resolve(path)] = { loaded: true, exports };
}
const pool = {};
stub("../db/database", pool);
stub("../utils/logger", { info() {}, error() {} });
stub("../middleware/jwtChecker", (_req, _res, next) => next());
stub("../middleware/adminChecker", (_req, _res, next) => next());
const router = require("../routes/developerRoutes");
const play = "https://play.google.com/store/apps/details?id=app.agrhi.com";
const apple = "https://apps.apple.com/in/app/agrhi/id12345";
const android = { platform: "android", package_name: "app.agrhi.com" };
const ios = { ...android, platform: "ios" };

function request(body, method = "POST") {
  const url = method === "POST" ? "/config" : "/updateConfig";
  return new Promise((resolve, reject) => {
    router({ method, url, body, user_id: "admin" }, {
      statusCode: 200,
      status(code) { this.statusCode = code; return this; },
      json(data) { resolve({ status: this.statusCode, ...data }); },
    }, reject);
  });
}

test("legacy Android, Android and iOS compare only their own builds", async () => {
  process.env.AGRHI_IOS_APP_STORE_ID = "12345";
  pool.query = async sql => ({ rows: [sql.includes("FROM ios_app_config")
    ? { latest_build_number: 5, url: apple }
    : { latest_build_number: 20, url: play }] });
  for (const identity of [{}, android]) {
    const result = await request({ ...identity, build_number: "10" });
    assert.equal(result.platform, "android");
    assert.equal(result.package_name, android.package_name);
    assert.equal(result.store_url, play);
    assert.equal(result.needs_update, true);
  }
  for (const build_number of [4, 5, 10]) {
    const result = await request({ ...ios, build_number });
    assert.equal(result.platform, "ios");
    assert.equal(result.store_url, apple);
    assert.equal(result.needs_update, build_number < 5);
  }
});

test("invalid identities and builds fail before querying", async () => {
  let calls = 0;
  pool.query = async () => { calls++; };
  for (const fields of [{ platform: "ios" }, { package_name: android.package_name },
    { ...ios, package_name: "other" }, { ...ios, platform: "web" },
    { ...android, build_number: "bad" }, { build_number: 0 }]) {
    const result = await request({ build_number: 1, ...fields });
    assert.equal(result.status, 400);
    assert.equal(result.needs_update, false);
  }
  assert.equal(calls, 0);
});

test("missing or incorrect store configuration never mandates an update", async () => {
  process.env.AGRHI_IOS_APP_STORE_ID = "12345";
  for (const [identity, url] of [[android, apple], [android, play + "&id=other"],
    [ios, play], [ios, null], [ios, apple + "6"], [ios, apple]]) {
    if (url === apple && identity === ios) delete process.env.AGRHI_IOS_APP_STORE_ID;
    pool.query = async () => ({ rows: [{ latest_build_number: 50, url }] });
    const result = await request({ ...identity, build_number: 1 });
    assert.equal(result.status, 200);
    assert.equal(result.store_url, null);
    assert.equal(result.needs_update, false);
  }
});

test("admin updates validate store identity and retain the Android default", async () => {
  process.env.AGRHI_IOS_APP_STORE_ID = "12345";
  const writes = [];
  pool.query = async (sql, values) => {
    writes.push([sql.match(/UPDATE (\w+)/)[1], values[3]]);
    return { rows: [{}], rowCount: 1 };
  };
  for (const body of [{ ...ios, url: play }, { url: apple },
    { ...android, package_name: "other", url: play }, { platform: "ios" }]) {
    assert.equal((await request(body, "PUT")).status, 400);
  }
  await request({ url: play }, "PUT");
  await request({ ...ios, url: apple }, "PUT");
  assert.deepEqual(writes, [["app_config", play], ["ios_app_config", apple]]);
});
