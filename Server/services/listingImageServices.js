const fs = require("node:fs/promises");
const path = require("node:path");
const { randomUUID } = require("node:crypto");
const sharp = require("sharp");
const { basePool } = require("../db/database");
const { isAdministrator } = require("./accountRoles");
const { compressImageInPlace } = require("../utils/imageCompressor");
const logger = require("../utils/logger");

const locations = {
  farm: { table: "farmer_products", id: "product_id", owner: "p.farmer_id", folder: "product_image" },
  retail: { table: "retailer_products", id: "product_id", owner: "r.user_id",
    join: "JOIN retailers r ON p.retailer_id=r.retailer_id", folder: "product_image" },
  shop: { table: "retailers", id: "retailer_id", owner: "p.user_id", folder: "shop_images" },
};
const refs = Object.values(locations).map(({ table }) => table).concat("disease_analysis_results");
const uploadRoot = path.join(__dirname, "..", "uploads");
const unavailable = () => Object.assign(new Error("Listing unavailable"), { status: 404 });

async function unlink(file) {
  try { await fs.unlink(file); }
  catch (error) { if (error.code !== "ENOENT") logger.warn("Listing media cleanup deferred"); }
}

async function retireImage(client, imageId) {
  if (!imageId) return null;
  const { rows: [image] } = await client.query(
    `DELETE FROM images i WHERE i.image_id=$1 AND ${refs.map(name =>
      `NOT EXISTS (SELECT 1 FROM ${name} WHERE image_id=i.image_id)`).join(" AND ")}
     RETURNING i.image_url`, [imageId],
  );
  return image?.image_url;
}

async function removeRetiredFile(kind, url) {
  const { folder } = locations[kind];
  const prefix = `/uploads/${folder}/`;
  const oldFilename = url?.startsWith(prefix) ? url.slice(prefix.length) : null;
  if (!oldFilename || !/^[a-z0-9_-]+\.(?:jpe?g|png)$/i.test(oldFilename)) return;
  try {
    const stillUsed = await basePool.query("SELECT 1 FROM images WHERE lower(image_url)=lower($1) LIMIT 1", [url]);
    if (!stillUsed.rowCount) await unlink(path.join(uploadRoot, folder, oldFilename));
  } catch {
    logger.warn("Listing media cleanup deferred");
  }
}

async function replaceListingImage(kind, file, listingId, actorId) {
  const { table, id, owner, join = "", folder } = locations[kind];
  const prefix = `/uploads/${folder}/`;
  const imageUrl = prefix + file.filename;
  const finalPath = path.join(uploadRoot, folder, file.filename);
  const newId = randomUUID();
  let client;
  let commitStarted = false;
  let discard = false;
  let retired;
  let published = false;
  let previous;
  try {
    if (typeof listingId !== "string" || !/^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$/i.test(listingId)) {
      throw Object.assign(new Error("Valid listing ID required"), { status: 400 });
    }
    const metadata = await sharp(file.path, { limitInputPixels: 40_000_000 }).metadata().catch(() => null);
    if (!["jpeg", "png"].includes(metadata?.format) || metadata.width * metadata.height > 40_000_000) {
      throw Object.assign(new Error("Use a valid JPEG or PNG image"), { status: 400 });
    }
    await compressImageInPlace(file.path);
    client = await basePool.connect();
    await client.query("BEGIN");
    await client.query("SELECT set_config('app.current_user_id', $1, true)", [actorId]);
    const admin = await isAdministrator(client, actorId, true);
    const { rows: [listing] } = await client.query(
      `SELECT p.image_id, i.image_url FROM ${table} p ${join}
       LEFT JOIN images i ON i.image_id=p.image_id
       WHERE p.${id}=$1 AND (${owner}=$2 OR $3) FOR UPDATE OF p`,
      [listingId, actorId, admin],
    );
    if (!listing) throw unavailable();
    previous = listing;
    await fs.rename(file.path, finalPath);
    published = true;
    await client.query("INSERT INTO images (image_id,image_url) VALUES ($1,$2)", [newId, imageUrl]);
    await client.query(`UPDATE ${table} SET image_id=$2 WHERE ${id}=$1`, [listingId, newId]);
    retired = await retireImage(client, listing.image_id);
    commitStarted = true;
    await client.query("COMMIT");
  } catch (error) {
    if (client) {
      try { await client.query("ROLLBACK"); }
      catch { discard = true; }
    }
    // A connection loss during COMMIT can leave the new reference durable.
    if (!commitStarted) await unlink(published ? finalPath : file.path);
    if (![400, 404].includes(error.status)) {
      logger.error("Listing image replacement failed", {
        kind,
        code: error.code,
        syscall: error.syscall,
      });
    }
    throw error;
  } finally {
    client?.release(discard);
  }

  if (retired !== imageUrl) await removeRetiredFile(kind, retired);
  return { image_id: newId, image_url: imageUrl, previous };
}

module.exports = { replaceListingImage, retireImage, removeRetiredFile };
