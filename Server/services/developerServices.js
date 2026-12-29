// Developer app config services
const pool = require("../db/database");
const logger = require("../utils/logger");
const { ADMIN_CATEGORY_ID } = require("./accountRoles");

const packageName = "app.agrhi.com";

function configTable(platform) {
  if (platform === "android") return "app_config";
  if (platform === "ios") return "ios_app_config";
  throw Object.assign(new Error("Invalid platform"), { status: 400 });
}

function storeUrl(value, platform) {
  if (typeof value !== "string" || value.length > 1024) return null;
  try {
    const url = new URL(value);
    if (url.protocol !== "https:" || url.username || url.password || url.port || url.href.includes("#")) return null;
    const packageIds = url.searchParams.getAll("id");
    if (platform === "android" && url.hostname === "play.google.com" &&
        ((url.pathname === "/store/apps/details" && packageIds.length === 1 && packageIds[0] === packageName) ||
         url.pathname === "/apps/testing/app.agrhi.com")) return url.href;
    const appleId = /^\/(?:[a-z]{2}\/)?app\/(?:[^/]+\/)?id(\d+)$/.exec(url.pathname)?.[1];
    if (platform === "ios" && url.hostname === "apps.apple.com" &&
        appleId && !appleId.startsWith("0") && appleId === process.env.AGRHI_IOS_APP_STORE_ID) {
      return url.href;
    }
  } catch {
    return null;
  }
  return null;
}

function validBuild(value) {
  if (typeof value !== "string" && typeof value !== "number") return false;
  return /^\d{1,10}$/.test(String(value)) && Number(value) <= 2147483647;
}

function validUpdate(config) {
  if (!config || typeof config !== "object" || Array.isArray(config)) return false;
  const { platform = "android" } = config;
  const fields = {
    platform: value => value === "android" || value === "ios",
    package_name: value => value === packageName,
    latest_build_number: value => validBuild(value) && Number(value) > 0,
    latest_version: value => typeof value === "string" && /^\d+(?:\.\d+){1,2}(?:[-+][\w.-]+)?$/.test(value) && value.length <= 64,
    update_message: value => typeof value === "string" && value.length <= 1000,
    url: value => storeUrl(value, platform) !== null,
  };
  const keys = Object.keys(config);
  return keys.some(key => key !== "platform" && key !== "package_name") && keys.every(key => Object.hasOwn(fields, key) && fields[key](config[key]));
}

exports.packageName = packageName;
exports.storeUrl = storeUrl;
exports.validBuild = validBuild;

// Keep the original singleton for legacy Android clients.
exports.getAppConfig = async (platform) => {
  logger.info("getAppConfig - Request");
  try {
    const result = await pool.query(`
      SELECT latest_build_number, latest_version, update_message, url, updated_at
      FROM ${configTable(platform)} WHERE id = 1
    `);
    logger.info("getAppConfig - Success", {
      latest_build_number: result.rows[0]?.latest_build_number,
    });
    return result.rows[0];
  } catch (error) {
    logger.error("getAppConfig - Error:", error);
    throw error;
  }
};

// Update app config fields (COALESCE preserves existing values)
exports.updateAppConfig = async (actorId, config) => {
  if (!validUpdate(config)) throw Object.assign(new Error("Invalid update configuration"), { status: 400 });
  const { platform = "android", latest_build_number, latest_version, update_message, url } = config;
  const result = await pool.query(
      `UPDATE ${configTable(platform)}
       SET
         latest_build_number = COALESCE($1, latest_build_number),
         latest_version = COALESCE($2, latest_version),
         update_message = COALESCE($3, update_message),
         url = COALESCE($4, url),
         updated_at = CURRENT_TIMESTAMP
       WHERE id = 1 AND EXISTS (
         SELECT 1 FROM user_details WHERE user_id=$5 AND category_id=$6
       )
       RETURNING latest_build_number, latest_version, update_message, url, updated_at`,
      [latest_build_number, latest_version, update_message, url === undefined ? null : storeUrl(url, platform),
        actorId, ADMIN_CATEGORY_ID],
  );
  if (!result.rowCount) throw Object.assign(new Error("Update configuration unavailable"), { status: 403 });
  logger.info("Application update configuration changed", {
      actorId,
      platform,
      latest_build_number,
      latest_version,
      changedFields: Object.keys(config),
  });
  return result.rows[0];
};
