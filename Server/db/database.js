const { Pool, types } = require("pg");
const { AsyncLocalStorage } = require("async_hooks");
const { isAdministrator, roleFor } = require("../services/accountRoles");

types.setTypeParser(1082, (val) => val);

const asyncLocalStorage = new AsyncLocalStorage();

const basePool = new Pool({
  connectionString: `postgresql://${process.env.DB_USER}:${process.env.DB_PASSWORD}@${process.env.DB_HOST}:${process.env.DB_PORT}/${process.env.DB_NAME}`,
  max: 20,
  idleTimeoutMillis: 30000,
});

class RLSEnabledPool {
  constructor(pool) {
    this.pool = pool;
  }

  async getUserRole(client, userId) {
    const result = await client.query(
      `SELECT ud.category_id, uc.category
       FROM user_details ud
       JOIN user_category uc ON ud.category_id = uc.category_id
       WHERE ud.user_id = $1`,
      [userId],
    );
    const row = result.rows[0];
    const role = roleFor(row?.category_id, row?.category);
    if (!role || (role === "agrhi_admin" && !await isAdministrator(client, userId, true))) {
      throw new Error("Account category unavailable");
    }
    return role;
  }

  async query(text, params) {
    const userId = asyncLocalStorage.getStore()?.userId;
    if (typeof userId !== "string" || userId.trim() === "") {
      return this.pool.query(text, params);
    }

    return this.accountTransaction(client => client.query(text, params));
  }

  async accountTransaction(work) {
    const userId = asyncLocalStorage.getStore()?.userId;
    if (!userId) throw new Error("Account context required");
    const client = await this.pool.connect();
    let discard = false;
    try {
      await client.query("BEGIN");
      const role = await this.getUserRole(client, userId);
      await client.query(`SET LOCAL ROLE ${role}`);
      await client.query("SELECT set_config('app.current_user_id', $1, true)", [userId]);
      const result = await work(client);
      await client.query("COMMIT");
      return result;
    } catch (error) {
      try { await client.query("ROLLBACK"); }
      catch { discard = true; }
      throw error;
    } finally {
      client.release(discard);
    }
  }
}

const enhancedPool = new RLSEnabledPool(basePool);

module.exports = {
  query: (text, params) => enhancedPool.query(text, params),
  accountTransaction: work => enhancedPool.accountTransaction(work),
  basePool,
  asyncLocalStorage,
};
