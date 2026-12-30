// Run via accountDeletion.ps1, never against a configured application DB.
const { test } = require("node:test");
const assert = require("node:assert/strict");
const { randomUUID, randomBytes } = require("node:crypto");
const fs = require("node:fs/promises");
const path = require("node:path");
const os = require("node:os");
const { Pool } = require("pg");
const express = require("express");
const bcrypt = require("bcrypt");

const root = path.resolve(__dirname, "../..");
const isolated = /^agrhi-deletion-[0-9a-f-]{36}$/.test(path.basename(root)) &&
  path.dirname(root) === path.resolve(os.tmpdir()) && process.env.DELETION_TEST_SECRET;

test("isolated PostgreSQL deletion lifecycle", { skip: !isolated }, async t => {
  const config = { host: "127.0.0.1", port: Number(process.env.DELETION_TEST_PORT),
    user: "deletion_test", password: process.env.DELETION_TEST_SECRET, database: "postgres", lock_timeout: 2500 };
  const db = new Pool(config);
  const api = new Pool({ ...config, options: "-c role=agrhi_app_user" });
  const pool = new Pool({ ...config, options: "-c role=deletion_test_worker" });
  t.after(() => Promise.all([api.end(), pool.end(), db.end()]));
  const one = async (sql, args) => (await db.query(sql, args)).rows[0];
  assert.equal(path.relative((await one("SHOW data_directory")).data_directory, path.join(root, "data")), "");
  await db.query(await fs.readFile(path.join(__dirname, "accountDeletion.fixture.sql"), "utf8"));
  const migrate = async (name, folder = "migrations") => {
    const dir = path.join(__dirname, "../db", folder);
    const file = (await fs.readdir(dir)).find(f => f.startsWith(name + "_"));
    await db.query(await fs.readFile(path.join(dir, file), "utf8"));
  };
  for (let n = 0; n <= 12; n++) await migrate(String(n).padStart(3, "0"));
  await db.query("GRANT SELECT, INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA public TO deletion_test_worker");
  const uploads = path.resolve(__dirname, "../uploads");
  await fs.mkdir(uploads);
  const key = () => randomBytes(32).toString("hex");
  const secret = key();
  Object.assign(process.env, { SECRET_KEY: key(), REFRESH_KEY: key(), AGRHI_DELETION_SECRET: secret,
    AGRHI_DELETION_INVENTORY: "verified", AGRHI_DELETION_UPLOAD_ROOT: uploads, AGRHI_DELETION_WORKER: "disabled" });
  const actor = randomUUID(), other = randomUUID(), farm = randomUUID(), chat = randomUUID(), shop = randomUUID();
  const email = "owner@example.test";
  const password = key();
  const hash = await bcrypt.hash(password, 4);
  await db.query("INSERT INTO users_auth VALUES ($1,$2,true,$3,'1',NULL),($4,'other@example.test',false,$3,'2',NULL)", [actor,email,hash,other]);
  await db.query("INSERT INTO user_details VALUES ($1,'/uploads/profile_images/a.jpg',NULL),($2,'/uploads/profile_images/b.jpg',NULL)", [actor,other]);
  const stub = (name, exports) => { require.cache[require.resolve(name)] = { loaded: true, exports }; };
  stub("../db/database", { basePool: api, query: api.query.bind(api),
    asyncLocalStorage: new (require("node:async_hooks").AsyncLocalStorage)() });
  stub("../utils/logger", { info() {}, warn() {}, error() {} });
  const mail = [];
  stub("../utils/emailSender", { sendAccountDeletionVerificationEmail: async (to, otp) => mail.push({ to, otp }) });
  const deletion = require("../services/accountDeletionServices");
  const worker = require("../services/accountDeletionWorker");
  const routes = require("../routes/accountDeletionRoutes");
  const login = require("../services/loginServices");
  const reset = require("../services/forgotPasswordService");
  const resetToken = key();
  const jwt = require("jsonwebtoken");
  const { binding } = require("../services/credentialBinding");
  function token(user_id, kind = "access") {
    const signing = kind === "access" ? process.env.SECRET_KEY : process.env.REFRESH_KEY;
    return jwt.sign({ user_id, kind, binding: binding(user_id, hash, signing, kind), jti: randomUUID() }, signing);
  }
  const bearer = token(actor), refresh = token(actor, "refresh");
  const app = express();
  app.use(express.json());
  app.use("/analytics", require("../routes/visitorAnalyticsRoutes").router);
  app.post("/public/start", routes.initiatePublic);
  app.post("/refresh", login.refreshToken);
  app.use(routes.router);
  const server = app.listen(0, "127.0.0.1");
  await new Promise(resolve => server.once("listening", resolve));
  t.after(() => server.close());
  async function post(endpoint, body = {}, auth) {
    const res = await fetch("http://127.0.0.1:" + server.address().port + endpoint, {
      method: "POST", headers: { "Content-Type": "application/json", ...(auth && { Authorization: "Bearer " + auth }) },
      body: JSON.stringify(body),
    });
    return { status: res.status, ...await res.json() };
  }
  const completed = [];
  const run = () => worker.processNext({ pool, root: uploads, sendCompletion: async to => completed.push(to) });
  await t.test("012 isolates platform builds, enforces grants and leaves legacy Android intact on rollback", async () => {
    const config = require("../services/developerServices");
    const android = await config.getAppConfig("android");
    assert.equal(android.latest_build_number,20);
    assert.equal((await config.getAppConfig("ios")).latest_build_number,null);
    const update = { platform:"ios", latest_build_number:3 };
    await assert.rejects(config.updateAppConfig(actor, update), { status:403 });
    await db.query("UPDATE user_details SET category_id=$1 WHERE user_id=$2",
      [require("../services/accountRoles").ADMIN_CATEGORY_ID,other]);
    assert.equal((await config.updateAppConfig(other,update)).latest_build_number,3);
    await assert.rejects(api.query("UPDATE ios_app_config SET latest_build_number=0"),{code:"23514"});
    assert.equal((await one("SELECT has_table_privilege('agrhi_consumer','ios_app_config','UPDATE') AS allowed")).allowed,false);
    await migrate("012","rollbacks");
    assert.equal((await one("SELECT to_regclass('public.ios_app_config') AS t")).t,null);
    assert.deepEqual(await config.getAppConfig("android"),android);
    await migrate("012");
    assert.equal((await config.getAppConfig("ios")).url,null);
  });
  await t.test("analytics deduplicates concurrent web visits and protects administrator totals", async () => {
    const url = "http://127.0.0.1:" + server.address().port + "/analytics";
    const visitorId = randomUUID();
    const visit = (source, headers={}) => fetch(url+"/visit", {
      method:"POST",headers:{"Content-Type":"application/json",...headers},body:JSON.stringify({source,visitorId}),
    });
    for (const res of await Promise.all([visit("web"),visit("web"),visit("web",{DNT:"1"}),visit("app")])) {
      assert.equal(res.status,204);
    }
    const summary = auth => fetch(url+"/summary?days=7",{headers:{Authorization:"Bearer "+auth}});
    assert.equal((await summary(bearer)).status,403);
    const totals = (await (await summary(token(other))).json()).totals;
    assert.deepEqual(totals,{web:{visitors:1,events:2,visits:1},app:{visitors:1,events:1}});
    await db.query("UPDATE user_details SET category_id=NULL WHERE user_id=$1",[other]);
  });
  await t.test("disabled, missing secret, wrong storage and unauthenticated requests", async () => {
    assert.equal(await run(), false);
    assert.equal((await post("/send-otp", {}, bearer)).status, 503);
    assert.equal((await post("/public/start", { email })).status, 503);
    process.env.AGRHI_DELETION_WORKER = "enabled";
    delete process.env.AGRHI_DELETION_SECRET;
    assert.equal(await run(), false);
    const errors = [];
    worker.startWorker({ reportFailure: operation => errors.push(operation) });
    assert.deepEqual(errors, ["configuration"]);
    process.env.AGRHI_DELETION_SECRET = secret;
    process.env.AGRHI_DELETION_UPLOAD_ROOT = root;
    assert.equal((await post("/public/start", { email })).status, 503);
    process.env.AGRHI_DELETION_UPLOAD_ROOT = uploads;
    assert.equal((await login.login("1", password, "app")).success,true);
    await assert.rejects(deletion.administratorRequest(other,actor), { status:403 });
    assert.equal((await post("/send-otp")).status, 401);
    assert.equal((await post("/send-otp", {}, token(other))).status, 400);
    assert.equal((await post("/public/start", { email: "unknown@example.test" })).status, 202);
    assert.equal(mail.length, 0);
    assert.equal((await post("/cancel", { receipt: key() })).status, 404);
  });

  await t.test("public verification, explicit consent, concurrent confirmation and cancellation", async () => {
    await post("/public/start", { email });
    assert.equal(mail[0].to, email);
    const bad = mail[0].otp === "000000" ? "111111" : "000000";
    assert.equal((await post("/public/verify", { email, otp: bad })).status, 400);
    const { verificationToken } = await post("/public/verify", { email, otp: mail[0].otp });
    assert.ok(verificationToken);
    assert.equal((await post("/public/confirm", { verificationToken, confirmed: false })).status, 400);
    const confirm = () => post("/public/confirm", { verificationToken, confirmed: true });
    const [a,b] = await Promise.all([confirm(),confirm()]);
    assert.equal(a.status, 202);
    assert.equal(a.receipt, b.receipt);
    assert.equal(a.canCancel, true);
    assert.equal(await run(), false);
    const receipt = a.receipt;
    assert.equal((await post("/cancel",{ receipt })).state, "canceled");
    assert.equal((await post("/status",{ receipt })).canCancel, false);
  });

  const { receipt } = await (async () => {
    assert.equal((await post("/send-otp", { userId: other }, bearer)).status, 200);
    assert.equal(mail.at(-1).to, email);
    const otp = mail.at(-1).otp;
    assert.equal((await post("/verify-otp", { otp }, token(actor))).status, 400);
    const { verificationToken } = await post("/verify-otp", { otp }, bearer);
    const body = { verificationToken, confirmed: true };
    assert.equal((await post("/request", body, token(other))).status, 400);
    assert.equal((await post("/request", body, bearer)).status, 202);
    return post("/request", body, bearer);
  })();
  const status = () => post("/status", { receipt });
  const job = await one("SELECT *,extract(epoch from next_attempt_at-created_at)::int AS delay FROM account_deletion_requests WHERE user_id=$1",[actor]);
  assert.equal(job.delay, 168*3600);
  const due = () => db.query("UPDATE account_deletion_requests SET next_attempt_at=now() WHERE id=$1",[job.id]);
  const state = () => one("SELECT state,failure,attempts FROM account_deletion_requests WHERE id=$1",[job.id]);
  await t.test("schedule, notification retry and non-cancelable deadline", async () => {
    await worker.processRequestNotice(async () => { throw new Error("mail unavailable"); }, pool);
    assert.ok((await one("SELECT request_notice_at>now() AS delayed FROM account_deletion_requests WHERE id=$1",[job.id])).delayed);
    await db.query("UPDATE account_deletion_requests SET request_notice_at=now() WHERE id=$1",[job.id]);
    let sent;
    await worker.processRequestNotice(async details => { sent = details; }, pool);
    assert.equal(sent.receipt, receipt);
    assert.equal(sent.to, email);
    await due();
    assert.equal(await run(), false);
    await db.query("UPDATE account_deletion_requests SET created_at=now()-interval '169 hours' WHERE id=$1",[job.id]);
    assert.equal((await post("/cancel",{ receipt })).status, 409);
  });

  const files = ["profile_images/a.jpg","profile_images/b.jpg","community/images/c.jpg","community/videos/compressed/c.mp4",
    "community/thumbnails/c.jpg","shop_images/s.jpg","product_image/p.jpg","images/d.jpg","product_image/shared.jpg"];
  for (const file of files) {
    const target = path.join(uploads,file);
    await fs.mkdir(path.dirname(target), { recursive:true });
    await fs.writeFile(target,"fixture");
  }
  await db.query("INSERT INTO farms VALUES ($1,$2)",[farm,actor]);
  await db.query("INSERT INTO chat_sessions(session_id,user_id) VALUES ($1,$2)",[chat,actor]);
  await db.query("INSERT INTO chat_messages(message_id,session_id,role,content) VALUES(gen_random_uuid(),$1,'user','fixture')",[chat]);
  await db.query("INSERT INTO community_posts(user_id,content,media_url,video_thumbnail) VALUES ($1,'erase','/uploads/community/images/c.jpg',NULL),($1,'video','/uploads/community/videos/compressed/c.mp4','/uploads/community/thumbnails/c.jpg'),($2,'keep',NULL,NULL)",[actor,other]);
  await db.query("INSERT INTO post_comments(post_id,user_id,content) VALUES(1,$1,'erase'),(3,$1,'erase')",[actor]);
  await db.query("INSERT INTO post_comments(post_id,user_id,content,parent_comment_id) VALUES(1,$1,'survivor',1),(3,$1,'other reply',2)",[other]);
  await db.query("INSERT INTO post_likes(post_id,user_id) VALUES(3,$1)",[actor]);
  await db.query("INSERT INTO password_reset_tokens(user_id,token_hash,expires_at) VALUES($1,$2,now()+interval '1 hour')",
    [actor,require("node:crypto").createHash("sha256").update(resetToken).digest("hex")]);
  assert.equal((await reset.verifyResetToken(resetToken)).success,true);
  for (const table of ["feedback","email_otp_verifications","farmer_shop_place"]) {
    await db.query("INSERT INTO "+table+" VALUES($1)",[actor]);
  }
  await db.query("INSERT INTO community_follows VALUES($1,$2)",[actor,other]);
  const [s,p,d,shared] = Array.from({length:4},()=>randomUUID());
  await db.query("INSERT INTO images VALUES ($1,'/uploads/shop_images/s.jpg'),($2,'/uploads/product_image/p.jpg'),($3,'/uploads/images/d.jpg'),($4,'/uploads/product_image/shared.jpg')",[s,p,d,shared]);
  await db.query("INSERT INTO retailers VALUES($1,$2,$3)",[shop,actor,s]);
  await db.query("INSERT INTO retailer_products(retailer_id,image_id) VALUES($1,$2)",[shop,p]);
  await db.query("INSERT INTO farmer_products(farmer_id,image_id) VALUES($1,$3),($2,$3)",[actor,other,shared]);
  await db.query("INSERT INTO disease_analysis_results VALUES($1,$2)",[actor,d]);

  await t.test("a worker lacking cleanup privileges cannot freeze an account", async () => {
    await worker.processNext({ root: uploads, pool: api });
    assert.equal((await state()).state, "queued");
    assert.equal((await state()).failure,"worker_permissions");
    assert.equal((await one("SELECT deletion_started_at FROM users_auth WHERE user_id=$1",[actor])).deletion_started_at,null);
    await due();
  });
  await t.test("missing parent guards prevent claim and 013 closes the legacy crop gap", async () => {
    await run();
    assert.equal((await state()).failure,"unverified_inventory");
    const before = await db.connect();
    try {
      await before.query("BEGIN");
      await before.query("UPDATE users_auth SET deletion_started_at=now() WHERE user_id=$1",[actor]);
      await before.query("INSERT INTO user_crops VALUES($1)",[farm]);
    } finally { await before.query("ROLLBACK"); before.release(); }
    await migrate("013");
    await db.query("INSERT INTO user_crops VALUES($1)",[farm]);
    await db.query("INSERT INTO farm_irrigation VALUES($1)",[farm]);
    await db.query("INSERT INTO chat_messages VALUES(gen_random_uuid(),$1,'user','active',now())",[chat]);
    await due();
  });
  await t.test("014 restores reporting, blocking and reversible moderation for a non-owner role", async () => {
    const safety = require("../services/userSafetyServices");
    const moderation = require("../services/moderationServices");
    await db.query("GRANT SELECT ON user_details TO agrhi_admin");
    const source = {source_type:"community_post",source_id:"1"};
    const report = {...source,content_id:actor,reason:"spam"};
    await assert.rejects(safety.submitReport(other,report),{status:404});
    assert.equal(await moderation.getSettings(),undefined);
    await migrate("014");
    const content = {reporterId:other, contentType:"community_post", contentId:"1", reason:"spam"};
    assert.equal((await moderation.submitReport(content)).report_count,1);
    await assert.rejects(moderation.submitReport(content),{status:409});
    const moderationId = (await one("SELECT id FROM content_moderation")).id;
    const member = async (viewer, query, params = []) => deletion.transaction(async client => {
      await client.query("SET LOCAL ROLE agrhi_consumer");
      await client.query("SELECT set_config('app.current_user_id',$1,true)", [viewer]);
      return client.query(query,params);
    },api);
    for (const action of ["hide","restore"]) {
      await moderation.takeAction({moderationId,adminId:other,action});
      const visible = await member(other,"SELECT id FROM community_posts WHERE id=1");
      assert.equal(visible.rowCount,action==="restore" ? 1 : 0);
    }
    await assert.rejects(member(other,"UPDATE moderation_settings SET high_priority_threshold=2"),{code:"42501"});
    await safety.submitReport(other,report);
    await assert.rejects(safety.submitReport(other,report),{status:409});
    await safety.block(other,actor,source);
    const blocked = async (viewer,subject) =>
      (await member(viewer,"SELECT user_pair_blocked($1,$2) AS b",[viewer,subject])).rows[0].b;
    assert.equal(await blocked(actor,other),true);
    assert.equal(await blocked(other,actor),true);
    await safety.unblock(other,actor);
    assert.equal(await blocked(actor,other),false);
    const {id} = await one("SELECT id FROM user_moderation_cases WHERE subject_id=$1",[actor]);
    for (const action of ["restrict","restore"]) {
      const state = await safety.action(other,id,{action,request_id:randomUUID(),scope:"community",reason:"test"});
      assert.equal(state.community_restricted,action==="restrict");
    }
  });
  await t.test("reports never override an administrator's hide or restore decision", async () => {
    const moderation = require("../services/moderationServices");
    const reporters = Array.from({ length: 8 }, () => randomUUID());
    await db.query("INSERT INTO users_auth(user_id) SELECT unnest($1::uuid[])", [reporters]);
    const { id } = await one("INSERT INTO community_posts(user_id,content) VALUES($1,'reviewed') RETURNING id", [other]);
    const limits = (high, hide, critical) => moderation.updateSettings({ adminId: other,
      highPriorityThreshold: high, autoHideThreshold: hide, criticalThreshold: critical });
    const report = async () => (await moderation.submitReport({ reporterId: reporters.pop(),
      contentType: "community_post", contentId: String(id), reason: "spam" })).status;
    const item = () => one("SELECT id,status,report_count FROM content_moderation WHERE content_id=$1", [String(id)]);
    const act = async action => moderation.takeAction({ moderationId: (await item()).id, adminId: other, action });
    try {
      await limits(2, 3, 9);
      assert.equal(await report(), "visible");
      await act("hide");
      assert.equal(await report(), "hidden", "a report must not publish hidden content");
      await limits(2, 4, 9);
      assert.equal((await item()).status, "hidden", "saving thresholds must not publish hidden content");

      assert.equal(await report(), "hidden");
      await act("restore");
      await limits(1, 2, 9);
      assert.equal((await item()).status, "visible", "saving thresholds must not undo a restore");
      assert.equal(await report(), "visible", "earlier reports were already reviewed");
      assert.equal(await report(), "hidden", "enough new reports still hide content");
      assert.equal((await item()).report_count, 5);
      await limits(2, 3, 9);
      assert.equal((await item()).status, "visible", "automatic hiding still follows the threshold");
    } finally {
      await limits(10, 25, 50);
      await db.query("DELETE FROM content_moderation WHERE content_id=$1", [String(id)]);
      await db.query("DELETE FROM content_reports WHERE content_id=$1", [String(id)]);
      await db.query("DELETE FROM community_posts WHERE id=$1", [id]);
      await db.query("DELETE FROM users_auth WHERE email IS NULL");
    }
  });
  await t.test("shop location and product description edits are saved", async () => {
    await db.query(`ALTER TABLE retailers ADD shop_name text, ADD shop_address text, ADD gst_number text,
      ADD business_type text, ADD license_number text, ADD is_verified boolean, ADD shop_number text,
      ADD latitude double precision, ADD longitude double precision;
      ALTER TABLE retailer_products ADD category text, ADD product_name text, ADD brand text, ADD price numeric,
      ADD unit text, ADD stock_qty numeric, ADD description text;
      GRANT SELECT, UPDATE ON retailers, retailer_products TO agrhi_app_user`);
    const retail = require("../services/retailManagementServices");
    const retailer_id = randomUUID(), product_id = randomUUID();
    const call = (handler, id, body, user_id = other) => new Promise(resolve => handler(
      { params: { id }, body, user_id },
      { statusCode: 200, status(code) { this.statusCode = code; return this; },
        json(data) { resolve({ status: this.statusCode, ...data }); } }));
    try {
      await db.query("INSERT INTO retailers(retailer_id,user_id,shop_name,latitude,longitude) VALUES($1,$2,'Shop',10,20)", [retailer_id, other]);
      await db.query("INSERT INTO retailer_products(product_id,retailer_id,product_name,description) VALUES($1,$2,'Seed','old')", [product_id, retailer_id]);
      const place = () => one("SELECT shop_name,latitude,longitude FROM retailers WHERE retailer_id=$1", [retailer_id]);
      assert.equal((await call(retail.updateRetailer, retailer_id, { shop_name: "New", latitude: 11.0168, longitude: "76.9558" })).status, 200);
      assert.deepEqual(await place(), { shop_name: "New", latitude: 11.0168, longitude: 76.9558 });
      for (const partial of [{}, { latitude: null, longitude: null }, { latitude: 1 }]) {
        await call(retail.updateRetailer, retailer_id, partial);
        assert.deepEqual(await place(), { shop_name: "New", latitude: 11.0168, longitude: 76.9558 });
      }
      for (const [latitude, longitude] of [["abc", 1], ["", ""], [91, 1], [1, -181], ["NaN", 1], [true, 1], [[1], 1]]) {
        assert.equal((await call(retail.updateRetailer, retailer_id, { latitude, longitude })).status, 400);
        assert.deepEqual(await place(), { shop_name: "New", latitude: 11.0168, longitude: 76.9558 });
      }
      assert.equal((await call(retail.updateRetailer, retailer_id, { latitude: 1, longitude: 1 }, actor)).status, 404);

      const text = async () => (await one("SELECT description FROM retailer_products WHERE product_id=$1", [product_id])).description;
      await call(retail.updateProduct, product_id, { description: "new" });
      assert.equal(await text(), "new");
      await call(retail.updateProduct, product_id, { brand: "B" });
      assert.equal(await text(), "new");
      await call(retail.updateProduct, product_id, { description: "" });
      assert.equal(await text(), "");
    } finally {
      await db.query("DELETE FROM retailer_products WHERE product_id=$1", [product_id]);
      await db.query("DELETE FROM retailers WHERE retailer_id=$1", [retailer_id]);
    }
  });
  await t.test("015 indexes farm products by seller and rolls back", async () => {
    const indexed = async () => (await one("SELECT to_regclass('public.farmer_products_farmer_idx') IS NOT NULL AS found")).found;
    await migrate("015");
    await migrate("015");
    assert.equal(await indexed(), true);
    await migrate("015", "rollbacks");
    assert.equal(await indexed(), false);
    await migrate("015");
  });
  await t.test("claim waits for uploads and invalidates access, refresh and late sync", async () => {
    const writer = await db.connect();
    try {
      await writer.query("BEGIN");
      await writer.query("SELECT 1 FROM users_auth WHERE user_id=$1 FOR KEY SHARE",[actor]);
      await Promise.all([run(),run()]);
      assert.equal((await state()).state,"queued");
    } finally { await writer.query("ROLLBACK"); writer.release(); }
    await due();
    await run();
    assert.equal((await state()).state,"processing");
    for (const value of [secret,""]) {
      process.env.AGRHI_DELETION_SECRET = value;
      assert.equal((await login.login("1",password,"app")).success,false);
      assert.equal((await reset.verifyResetToken(resetToken)).success,false);
      assert.equal((await post("/send-otp",{},bearer)).status,410);
      assert.equal((await post("/refresh",{refresh_token:refresh})).status,410);
    }
    process.env.AGRHI_DELETION_SECRET = secret;
    await assert.rejects(db.query("INSERT INTO feedback VALUES($1)",[actor]),{code:"P4410"});
    await assert.rejects(db.query("INSERT INTO user_crops VALUES($1)",[farm]),{code:"P4410"});
    await assert.rejects(db.query("INSERT INTO farms_soil_types VALUES($1)",[farm]),{code:"P4410"});
    await assert.rejects(db.query("INSERT INTO chat_messages VALUES(gen_random_uuid(),$1,'user','late')",[chat]),{code:"P4410"});
  });
  await t.test("database fault rolls back records, retries and preserves other users", async () => {
    await db.query("REVOKE DELETE ON feedback FROM deletion_test_worker");
    await run();
    assert.equal((await state()).failure,"cleanup_retry");
    assert.equal((await state()).state,"processing");
    assert.equal(await run(),false);
    assert.ok(await one("SELECT 1 FROM users_auth WHERE user_id=$1",[actor]));
    await db.query("GRANT DELETE ON feedback TO deletion_test_worker");
    await due();
    await run();
    assert.equal((await state()).state,"cleanup");
    assert.equal((await status()).state,"cleanup");
    for (const table of ["chat_sessions","chat_messages","user_crops","farms","feedback","post_likes","community_follows",
      "content_reports","user_reports","user_moderation_cases","user_moderation_actions",
      "retailers","retailer_products","disease_analysis_results","password_reset_tokens","email_otp_verifications","farmer_shop_place"]) {
      assert.equal((await one("SELECT count(*)::int AS n FROM "+table)).n,0,table);
    }
    assert.equal((await one("SELECT user_id FROM users_auth")).user_id,other);
    assert.equal((await one("SELECT farmer_id FROM farmer_products")).farmer_id,other);
    assert.equal((await one("SELECT image_id FROM images")).image_id,shared);
    assert.equal((await one("SELECT content FROM community_posts WHERE id=3")).content,"keep");
    assert.deepEqual(await one("SELECT user_id,content,media_url FROM community_posts WHERE id=1"),{ user_id:null,content:"",media_url:null });
    assert.equal((await one("SELECT count(*)::int AS n FROM post_comments WHERE user_id=$1 AND parent_comment_id IS NULL",[other])).n,2);
    assert.equal((await post("/refresh",{refresh_token:refresh})).status,410);
    await assert.rejects(db.query("INSERT INTO feedback VALUES($1)",[actor]),{code:"P4410"});
  });
  await t.test("missing storage prevents completion, retries are idempotent, shared images survive", async () => {
    const folder = path.join(uploads,"community/images");
    await fs.rename(folder,folder+".offline");
    await run();
    assert.equal((await state()).failure,"cleanup_retry");
    assert.equal((await status()).state,"cleanup");
    await fs.rename(folder+".offline",folder);
    await fs.unlink(path.join(folder,"c.jpg"));
    await due();
    for(let i=0;i<12 && (await state()).state==="cleanup";i++) await run();
    assert.equal((await status()).state,"completed");
    assert.equal((await one("SELECT count(*)::int AS n FROM account_deletion_media")).n,0);
    for (const name of files) {
      const exists=await fs.stat(path.join(uploads,name)).then(()=>true,()=>false);
      assert.equal(exists,name===files[1] || name===files[8],name);
    }
  });
  await t.test("scheduled worker sends completion and prunes expired records only", async t => {
    await db.query("UPDATE account_deletion_rates SET expires_at=now()-interval '1 hour'");
    await db.query("UPDATE account_deletion_requests SET updated_at=now()-interval '31 days' WHERE state='canceled'");
    process.env.AGRHI_DELETION_WORKER_DATABASE_URL =
      `postgresql://deletion_test:${config.password}@127.0.0.1:${config.port}/postgres?options=-c%20role%3Ddeletion_test_worker`;
    let tick;
    // Execute the actual timer callback once without leaving a worker running.
    const timer = t.mock.method(global, "setInterval", (callback, ms) => {
      assert.equal(ms, 3000);
      tick = callback;
      return { unref() {} };
    });
    try {
      worker.startWorker({
        sendRequestNotice: () => assert.fail("unexpected request notice"),
        sendCompletion: async to => completed.push(to),
        reportFailure: (operation, failure) => { throw failure; },
      });
    } finally { timer.mock.restore(); }
    await tick();
    assert.deepEqual(completed,[email]);
    assert.equal(await run(),false);
    assert.equal((await one("SELECT count(*)::int AS n FROM account_deletion_rates")).n,0);
    assert.equal((await one("SELECT count(*)::int AS n FROM account_deletion_requests")).n,1);
    assert.deepEqual(await one("SELECT notice_sent,contact_sealed FROM account_deletion_requests"),{notice_sent:true,contact_sealed:null});
    await migrate("014","rollbacks");
    assert.equal(await require("../services/moderationServices").getSettings(),undefined);
    await migrate("013","rollbacks");
    await migrate("013");
    await migrate("014");
  });
});
