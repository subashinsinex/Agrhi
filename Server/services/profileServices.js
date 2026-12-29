const fs = require("node:fs/promises");
const path = require("node:path");
const sharp = require("sharp");
const { compressImageInPlace } = require("../utils/imageCompressor");
const { basePool } = require("../db/database");
const bcrypt = require("bcrypt");
const { v4: uuidv4 } = require("uuid");
const logger = require("../utils/logger");
const pool = basePool;
const terms = require("./termsServices");
const { ADMIN_CATEGORY_ID, PUBLIC_ROLES } = require("./accountRoles");
const { invalidateResetTokens } = require("./forgotPasswordService");
const passwordPolicy = require("./passwordPolicy");

async function validateSignupCategory(client, categoryId) {
  if (typeof categoryId === "string" && /^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$/i.test(categoryId) &&
      categoryId.toLowerCase() !== ADMIN_CATEGORY_ID) {
    const { rowCount } = await client.query(
      `SELECT 1 FROM user_category WHERE category_id=$1 AND category::text=ANY($2::text[]) FOR SHARE`,
      [categoryId, [...PUBLIC_ROLES.keys()]],
    );
    if (rowCount === 1) return;
  }
  throw Object.assign(new Error("Select a supported account category"), { code: "PROFILE_CATEGORY_INVALID" });
}

// Generate unique UUID for any table
async function generateUniqueId(client, tableName, idColumn) {
  logger.info("Generating unique ID", { tableName, idColumn });
  let id, exists;
  do {
    id = uuidv4();
    const check = await client.query(
      `SELECT 1 FROM ${tableName} WHERE ${idColumn} = $1`,
      [id],
    );
    exists = check.rowCount > 0;
  } while (exists);
  logger.info("Generated unique ID", { id, tableName });
  return id;
}

// Get full user profile by user_id
async function getUserById(userId) {
  logger.info("Fetching user by ID", { userId });
  const sql = `
    SELECT 
      ua.user_id, 
      ua.phone_number, 
      ua.email,
      ua.email_verified,
      uc.category AS user_category,
      ud.name, 
      ud.dob, 
      ud.address, 
      ud.pincode, 
      ud.category_id,
      ud.updated_at,
      ud.pic_url
    FROM users_auth ua
    JOIN user_details ud ON ua.user_id = ud.user_id
    JOIN user_category uc ON ud.category_id = uc.category_id
    WHERE ua.user_id = $1;
  `;

  try {
    const result = await pool.query(sql, [userId]);
    logger.info("User fetched", { userId, found: result.rows.length > 0 });
    return result.rows[0];
  } catch (error) {
    logger.error("Error fetching user by ID", { userId, error });
    throw error;
  }
}

// Create new user (auth + details)
async function createUser(newUser) {
  if (!passwordPolicy.validNewPassword(newUser?.password)) {
    throw Object.assign(new Error(passwordPolicy.message), { code: "PROFILE_PASSWORD_INVALID" });
  }
  const client = await pool.connect();

  try {
    await client.query("BEGIN");
    await validateSignupCategory(client, newUser.category_id);
    // Check for duplicate phone/email
    const existingCheck = await client.query(
      `SELECT phone_number, email FROM users_auth WHERE phone_number = $1 OR email = $2`,
      [newUser.phone_number, newUser.email],
    );

    if (existingCheck.rows.length > 0) {
      const existing = existingCheck.rows[0];
      if (
        existing.phone_number === newUser.phone_number &&
        existing.email === newUser.email
      ) {
        throw new Error("Phone number and email already exist");
      } else if (existing.phone_number === newUser.phone_number) {
        throw new Error("Phone number already exist");
      } else if (existing.email === newUser.email) {
        throw new Error("Email already exist");
      }
    }

    const user_id = await generateUniqueId(client, "users_auth", "user_id");
    const hashedPassword = await bcrypt.hash(newUser.password, 10);
    logger.info("Password hashed for new user", { user_id });

    // Insert into users_auth
    await client.query(
      `INSERT INTO users_auth (user_id, password, phone_number, email)
       VALUES ($1, $2, $3, $4)`,
      [user_id, hashedPassword, newUser.phone_number, newUser.email],
    );

    // Insert into user_details
    await client.query(
      `INSERT INTO user_details (user_id, name, dob, address, pincode, category_id, created_at)
       VALUES ($1, $2, $3, $4, $5, $6, CURRENT_TIMESTAMP)`,
      [
        user_id,
        newUser.name,
        newUser.dob,
        newUser.address,
        newUser.pincode,
        newUser.category_id,
      ],
    );

    if (newUser.termsAcceptance !== undefined) {
      await terms.accept(user_id, newUser.termsAcceptance, client);
    }
    await client.query("COMMIT");
    logger.info("User created successfully", { user_id });
    return { message: "User created successfully", user_id };
  } catch (error) {
    logger.warn("Registration did not complete");
    await client.query("ROLLBACK");
    throw error;
  } finally {
    client.release();
  }
}

// Update user auth and details (only provided fields)
async function updateUser(user_id, updatedUser) {
  const client = await pool.connect();
  logger.info("Updating user", { user_id });

  try {
    await client.query("BEGIN");

    // Check user exists and get email_verified status
    const authRes = await client.query(
      `SELECT email_verified FROM users_auth WHERE user_id = $1 FOR UPDATE`,
      [user_id],
    );

    if (authRes.rowCount === 0) {
      logger.error("User not found for update", { user_id });
      throw new Error("User not found");
    }

    const { email_verified } = authRes.rows[0];

    // Update email only if not yet verified
    if (!email_verified && updatedUser.email) {
      const changed = await client.query(
        "UPDATE users_auth SET email = $1 WHERE user_id = $2 AND email IS DISTINCT FROM $1",
        [updatedUser.email, user_id],
      );
      if (changed.rowCount) await invalidateResetTokens(client, user_id);
    }

    // Build dynamic update for user_details
    const detailSet = [];
    const detailValues = [];
    let idx = 1;

    const fields = ["name", "dob", "address", "pincode"];
    for (const field of fields) {
      if (Object.prototype.hasOwnProperty.call(updatedUser, field)) {
        detailSet.push(`${field} = $${idx++}`);
        detailValues.push(updatedUser[field]);
      }
    }

    if (detailSet.length > 0) {
      detailValues.push(user_id);
      await client.query(
        `UPDATE user_details
         SET ${detailSet.join(", ")}, updated_at = NOW()
         WHERE user_id = $${idx}`,
        detailValues,
      );
      logger.info("User details updated", { user_id, fields: detailSet });
    }

    await client.query("COMMIT");
    logger.info("User updated successfully", { user_id });
    return { message: "User updated successfully" };
  } catch (error) {
    logger.error("Error updating user", { user_id, error });
    await client.query("ROLLBACK");
    throw error;
  } finally {
    client.release();
  }
}

const profileDir = path.join(__dirname, "..", "uploads", "profile_images");
const prefix = "/uploads/profile_images/";

async function unlink(file) {
  try {
    await fs.unlink(file);
  } catch (error) {
    if (error.code !== "ENOENT") logger.warn("Profile photo cleanup failed", { code: error.code });
  }
}

async function removeRetiredPhoto(url) {
  const name = url?.startsWith(prefix) ? url.slice(prefix.length) : null;
  if (!name || /default/i.test(name) || !/^[a-z0-9_-]+\.(?:jpe?g|png|webp)$/i.test(name)) return;
  try {
    const used = await pool.query(
      "SELECT 1 FROM user_details WHERE lower(pic_url)=lower($1) LIMIT 1", [url],
    );
    if (!used.rowCount) await unlink(path.join(profileDir, name));
  } catch {
    logger.warn("Could not verify retired profile photo references");
  }
}

async function prepareProfilePhoto(file) {
  // Sharp can retain file handles on Windows, even after a failed decode.
  // Read the size-limited upload once for both validation and compression.
  const image = sharp(await fs.readFile(file.path), { limitInputPixels: 40_000_000 });
  const metadata = await image.metadata().catch(() => null);
  if (!["jpeg", "png", "webp"].includes(metadata?.format)) {
    throw Object.assign(new Error("Use a valid JPEG, PNG or WebP image"), { status: 400 });
  }
  await compressImageInPlace(file.path, { image, width: 512, quality: 70 });
  await fs.mkdir(profileDir, { recursive: true });
}

// null is an explicit removal. Both operations serialize on the same profile.
async function replaceProfilePicture(userId, file) {
  const url = file === null ? "no-image" : prefix + file.filename;
  const finalPath = file && path.join(profileDir, file.filename);
  let client;
  let previous;
  let published = false;
  let committing = false;
  let discard = false;
  try {
    if (!userId) throw Object.assign(new Error("User not authenticated"), { status: 401 });
    if (file) await prepareProfilePhoto(file);

    client = await pool.connect();
    await client.query("BEGIN");
    const { rows: [profile] } = await client.query(
      "SELECT pic_url FROM user_details WHERE user_id=$1 FOR UPDATE", [userId],
    );
    if (!profile) throw Object.assign(new Error("User not found"), { status: 404 });
    previous = profile.pic_url;
    if (file) {
      await fs.rename(file.path, finalPath);
      published = true;
    }
    const updated = await client.query(
      "UPDATE user_details SET pic_url=$1, updated_at=clock_timestamp() WHERE user_id=$2",
      [url, userId],
    );
    if (updated.rowCount !== 1) throw new Error("Profile picture was not updated");
    committing = true;
    await client.query("COMMIT");
  } catch (error) {
    if (client) {
      try { await client.query("ROLLBACK"); }
      catch { discard = true; }
    }
    if (!committing) {
      if (file) await unlink(published ? finalPath : file.path);
    } else {
      // A lost COMMIT reply does not prove rollback. Wait for the original
      // row lock to settle before checking either file on a fresh connection.
      client.release(true);
      client = null;
      try {
        await pool.query("SELECT 1 FROM user_details WHERE user_id=$1 FOR UPDATE", [userId]);
        await removeRetiredPhoto(url);
        await removeRetiredPhoto(previous);
      } catch {
        logger.warn("Profile photo commit outcome unknown; retaining both files");
      }
    }
    throw error;
  } finally {
    client?.release(discard);
  }

  if (previous !== url) await removeRetiredPhoto(previous);
  return url;
}

module.exports = {
  getUserById,
  createUser,
  updateUser,
  replaceProfilePicture,
};
